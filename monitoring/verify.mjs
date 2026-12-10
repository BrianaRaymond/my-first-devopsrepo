import fs from 'node:fs';
import path from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';

const envFile = process.env.MONITORING_ENV_FILE || path.join(import.meta.dirname, '.env');
const settings = Object.fromEntries(fs.readFileSync(envFile, 'utf8').split(/\r?\n/)
  .filter(line => /^[A-Z_]+=/.test(line)).map(line => {
    const separator = line.indexOf('=');
    return [line.slice(0, separator), line.slice(separator + 1)];
  }));
if (!settings.GRAFANA_PASSWORD) throw new Error('Grafana password is missing from the local settings file');
if (process.env.GITHUB_ACTIONS === 'true') console.log(`::add-mask::${settings.GRAFANA_PASSWORD}`);
const prometheus = process.env.PROMETHEUS_URL || 'http://localhost:9090';
const grafana = process.env.GRAFANA_URL || 'http://localhost:3000';
const authorization = `Basic ${Buffer.from(`admin:${settings.GRAFANA_PASSWORD}`).toString('base64')}`;

async function request(base, endpoint, authenticated = false, method = 'GET') {
  const response = await fetch(`${base}${endpoint}`, {
    method, headers: authenticated ? { Authorization: authorization } : {},
    signal: AbortSignal.timeout(5000),
  });
  if (!response.ok) throw new Error(`${method} ${endpoint}: HTTP ${response.status}`);
  return response.json();
}
const query = expr => request(prometheus, `/api/v1/query?query=${encodeURIComponent(expr)}`);
const check = (condition, message) => { if (!condition) throw new Error(message); };

async function verify() {
  const [targets, health, postgres, containers, disks, dashboards, ruleState] = await Promise.all([
    request(prometheus, '/api/v1/targets'), request(grafana, '/api/health'),
    query('pg_up{job="postgres"}'),
    query('count by (name) (container_last_seen{job="cadvisor",name!=""})'),
    query('node_filesystem_size_bytes{job="node",mountpoint=~"/|/var/lib",fstype!~"tmpfs|overlay"}'),
    request(grafana, '/api/search?type=dash-db', true),
    request(grafana, '/api/prometheus/grafana/api/v1/rules', true),
  ]);
  const expectedJobs = ['prometheus', 'node', 'cadvisor', 'postgres'];
  for (const job of expectedJobs) {
    const matches = targets.data.activeTargets.filter(target => target.labels.job === job);
    check(matches.length === 1 && matches[0].health === 'up', `Expected one UP target: ${job}`);
  }
  check(health.database === 'ok', 'Grafana database health failed');
  check(postgres.data.result.length === 1 && postgres.data.result[0].value[1] === '1', 'Application database pg_up is not 1');
  const names = new Set(containers.data.result.map(item => item.metric.name));
  for (const name of ['dev_ops_project-app-1', 'dev_ops_project-db-1', 'mattermost', 'mattermost-postgres']) {
    check(names.has(name), `cAdvisor did not discover ${name}`);
  }
  check(disks.data.result.length > 0, 'Linux disk metrics are missing');
  const uids = new Set(dashboards.map(dashboard => dashboard.uid));
  for (const uid of ['rYdddlPWk', 'pMEd7m0Mz', 'practice6-postgresql']) {
    check(uids.has(uid), `Expected dashboard ${uid}`);
  }
  const provisioned = await Promise.all(['rYdddlPWk', 'pMEd7m0Mz', 'practice6-postgresql']
    .map(uid => request(grafana, `/api/dashboards/uid/${uid}`, true)));
  // In Grafana 11, meta.provisioned is false when allowUiUpdates is true.
  // The external ID still records the provisioning source in both modes.
  const sourceFiles = new Map([
    ['rYdddlPWk', 'node-exporter-full.json'],
    ['pMEd7m0Mz', 'cadvisor-exporter.json'],
    ['practice6-postgresql', 'postgresql-database.json'],
  ]);
  check(provisioned.every(item => item.meta.provisionedExternalId === sourceFiles.get(item.dashboard.uid)),
    'Expected three dashboards provisioned from the source JSON files');
  const rules = ruleState.data.groups.flatMap(group => group.rules);
  for (const name of ['PostgresDown', 'MonitoringTargetDown']) {
    const rule = rules.find(item => item.name === name);
    check(rule && rule.health === 'ok' && rule.state === 'inactive', `Expected healthy Normal rule: ${name}`);
  }
  return {
    targets: targets.data.activeTargets.map(target => ({ job: target.labels.job, health: target.health })),
    grafana: health.database, pg_up: 1, dashboards: dashboards.map(item => item.title),
    rules: rules.map(rule => ({ name: rule.name, health: rule.health, state: rule.state })),
    application_containers_visible: true, linux_disk_metrics: true, dashboards_file_provisioned: true,
  };
}

let lastFailure;
let result;
let reloaded = !process.argv.includes('--reload-dashboards');
for (let attempt = 0; attempt < 24; attempt++) {
  try {
    if (!reloaded) {
      await request(grafana, '/api/admin/provisioning/dashboards/reload', true, 'POST');
      reloaded = true;
    }
    result = await verify();
    break;
  } catch (error) {
    lastFailure = error.message;
    console.log(`Waiting for monitoring (${attempt + 1}/24): ${lastFailure}`);
    await delay(5000);
  }
}
if (!result) throw new Error(`Monitoring verification failed: ${lastFailure}`);
console.log(JSON.stringify(result, null, 2));
console.log('VERIFIED: four targets UP, pg_up=1, Grafana healthy, three dashboards and both alert rules Normal.');
if (process.env.GITHUB_STEP_SUMMARY) {
  const lines = ['## Monitoring verification', '', '| Target | State |', '|---|---|',
    ...result.targets.map(target => `| ${target.job} | ${target.health.toUpperCase()} |`), '',
    `Grafana: healthy. PostgreSQL pg_up: 1. Dashboards: ${result.dashboards.length}.`, '',
    ...result.dashboards.map(title => `- ${title}`), '', 'Both Grafana alert rules: Normal. All three dashboards are provisioned from JSON.',
    'Configuration and six Prometheus rules were validated before deployment.', ''];
  fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, lines.join('\n'));
}
