[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$root = $PSScriptRoot
$envFile = Join-Path $root '.env'
$composeFile = Join-Path $root 'docker-compose.monitoring.yml'

function Invoke-Docker {
    & docker @args
    if ($LASTEXITCODE -ne 0) { throw 'Docker command failed; preparation stopped.' }
}

function New-RandomHex([int]$Length) {
    $buffer = New-Object byte[] $Length
    $random = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $random.GetBytes($buffer) } finally { $random.Dispose() }
    return ([BitConverter]::ToString($buffer)).Replace('-', '').ToLowerInvariant()
}

foreach ($network in @('dev_ops_project_app_net', 'mattermost_migration_network')) {
    & docker network inspect $network --format '{{.Name}}' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Required external network is missing: $network" }
}
$database = (& docker exec dev_ops_project-db-1 printenv POSTGRES_DB).Trim()
if ($LASTEXITCODE -ne 0 -or $database -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
    throw 'The practice 2 PostgreSQL database is not ready.'
}

if (-not (Test-Path -LiteralPath $envFile)) {
    $grafanaPassword = New-RandomHex 16
    $exporterPassword = New-RandomHex 24
    $settings = "GRAFANA_PASSWORD=$grafanaPassword`nPG_EXPORTER_PASSWORD=$exporterPassword`nAPP_DB_HOST=db`nAPP_DB_NAME=$database`n"
    [IO.File]::WriteAllText($envFile, $settings, (New-Object Text.UTF8Encoding($false)))
    Write-Host 'Created monitoring/.env with random passwords; values are not printed.'
}
$values = @{}
foreach ($line in [IO.File]::ReadAllLines($envFile)) {
    if ($line -match '^([A-Z_]+)=(.*)$') { $values[$matches[1]] = $matches[2] }
}
$exporterPassword = $values['PG_EXPORTER_PASSWORD']
if ($exporterPassword -notmatch '^[a-f0-9]{48}$' -or $values['APP_DB_NAME'] -ne $database) {
    throw 'Unexpected local monitoring settings; existing values were preserved.'
}

# The script uses the existing database owner inside the DB container.
# No application records are changed, and the exporter is not a superuser.
$sql = @"
SELECT 'CREATE ROLE exporter LOGIN' WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'exporter')
\gexec
ALTER ROLE exporter WITH LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE INHERIT NOREPLICATION PASSWORD '$exporterPassword';
ALTER ROLE exporter SET default_transaction_read_only = on;
SELECT format('GRANT CONNECT ON DATABASE %I TO exporter', current_database())
\gexec
GRANT pg_read_all_stats TO exporter;
SELECT rolname, rolsuper, rolcreatedb, rolcreaterole FROM pg_roles WHERE rolname = 'exporter';
"@
$sql | & docker exec -i dev_ops_project-db-1 sh -c 'exec psql -U $POSTGRES_USER -d $POSTGRES_DB -v ON_ERROR_STOP=1'
if ($LASTEXITCODE -ne 0) { throw 'Failed to prepare the dedicated monitoring role.' }

# docker cp works from both Windows and a containerized self-hosted runner.
# The daemon cannot bind-mount paths that exist only inside the runner container.
Invoke-Docker volume create practice6_monitoring_config | Out-Null
$helper = 'practice6-config-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
$helperCreated = $false
try {
    Invoke-Docker create --name $helper --network none --mount 'type=volume,source=practice6_monitoring_config,target=/config' alpine:3.20 sh -c 'chmod -R a+rX /config' | Out-Null
    $helperCreated = $true
    Invoke-Docker cp (Join-Path $root 'prometheus') "${helper}:/config/"
    Invoke-Docker cp (Join-Path $root 'grafana') "${helper}:/config/"
    Invoke-Docker start -a $helper
} finally {
    if ($helperCreated) { & docker rm $helper | Out-Null }
}

Invoke-Docker compose --env-file $envFile -f $composeFile config --quiet
Invoke-Docker run --rm --network none --mount 'type=volume,source=practice6_monitoring_config,target=/etc/monitoring,readonly' --entrypoint /bin/promtool prom/prometheus:v2.53.0 check config /etc/monitoring/prometheus/prometheus.yml
foreach ($ruleFile in @('nodes.yml', 'containers.yml')) {
    Invoke-Docker run --rm --network none --mount 'type=volume,source=practice6_monitoring_config,target=/etc/monitoring,readonly' --entrypoint /bin/promtool prom/prometheus:v2.53.0 check rules "/etc/monitoring/prometheus/alerts/$ruleFile"
}
Write-Host 'READY: monitoring configuration and Prometheus rules are valid.'
Write-Host 'Start: docker compose --env-file monitoring/.env -f monitoring/docker-compose.monitoring.yml up -d'
