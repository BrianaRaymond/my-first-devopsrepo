#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "$0")/common.sh"
test -r "$monitoring_env_file"
for network in dev_ops_project_app_net mattermost_migration_network; do
  docker network inspect "$network" --format '{{.Name}}'
done
docker compose "${compose_args[@]}" config --quiet
"$node_bin" - "$monitoring_root/grafana/dashboards" <<'JS'
const fs = require('node:fs');
const path = require('node:path');
const folder = process.argv[2];
const seen = new Set();
const files = fs.readdirSync(folder).filter(name => name.endsWith('.json'));
if (files.length < 3) throw new Error('Expected three source dashboards');
for (const file of files) {
  const dashboard = JSON.parse(fs.readFileSync(path.join(folder, file), 'utf8'));
  if (!dashboard.uid || !dashboard.title || !Array.isArray(dashboard.panels) || seen.has(dashboard.uid)) {
    throw new Error(`Invalid or duplicate dashboard: ${file}`);
  }
  seen.add(dashboard.uid);
  console.log(`Dashboard JSON valid: ${dashboard.title}`);
}
JS

# Validate an isolated copy. The live config volume is untouched in this phase.
candidate="practice6-monitoring-candidate-${GITHUB_RUN_ID:-local}-$(date +%s)-${GITHUB_RUN_ATTEMPT:-1}"
helper="${candidate}-copy"
validated=0
cleanup_validation() {
  docker rm -f "$helper" >/dev/null 2>&1 || true
  if [[ "$validated" != 1 ]]; then docker volume rm "$candidate" >/dev/null 2>&1 || true; fi
}
trap cleanup_validation EXIT
docker volume create "$candidate" >/dev/null
docker create --name "$helper" --network none \
  --mount "type=volume,source=$candidate,target=/config" \
  alpine:3.20 sh -c 'chmod -R a+rX /config' >/dev/null
docker cp "$monitoring_root/prometheus" "$helper:/config/"
docker cp "$monitoring_root/grafana" "$helper:/config/"
docker start -a "$helper"
docker run --rm --network none \
  --mount "type=volume,source=$candidate,target=/etc/monitoring,readonly" \
  --entrypoint /bin/promtool prom/prometheus:v2.53.0 \
  check config /etc/monitoring/prometheus/prometheus.yml
for rule_file in nodes.yml containers.yml; do
  docker run --rm --network none \
    --mount "type=volume,source=$candidate,target=/etc/monitoring,readonly" \
    --entrypoint /bin/promtool prom/prometheus:v2.53.0 \
    check rules "/etc/monitoring/prometheus/alerts/$rule_file"
done
printf '%s\n' "$candidate" > "$monitoring_state_dir/candidate-volume"
validated=1
echo 'VALIDATED: Compose, three dashboards, Prometheus config and all six file-based rules.'
