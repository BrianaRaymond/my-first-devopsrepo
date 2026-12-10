[CmdletBinding()]
param([int]$TimeoutSeconds = 120)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$expectedJobs = @('prometheus', 'node', 'cadvisor', 'postgres')
$deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
$ready = $false
$lastFailure = 'The services have not finished starting.'
do {
    try {
        $response = Invoke-RestMethod 'http://localhost:9090/api/v1/targets' -TimeoutSec 5
        $targets = @($response.data.activeTargets)
        foreach ($job in $expectedJobs) {
            $matching = @($targets | Where-Object { $_.labels.job -eq $job })
            if ($matching.Count -ne 1 -or $matching[0].health -ne 'up') {
                throw "Expected exactly one UP target for job: $job"
            }
        }
        $grafana = Invoke-RestMethod 'http://localhost:3000/api/health' -TimeoutSec 5
        if ($grafana.database -ne 'ok') { throw 'Grafana database health check failed.' }
        $postgresQuery = [Uri]::EscapeDataString('pg_up{job="postgres"}')
        $postgres = Invoke-RestMethod "http://localhost:9090/api/v1/query?query=$postgresQuery" -TimeoutSec 5
        if (@($postgres.data.result).Count -ne 1 -or $postgres.data.result[0].value[1] -ne '1') {
            throw 'The exporter is reachable, but PostgreSQL is not yet confirmed UP.'
        }
        $containerQuery = [Uri]::EscapeDataString('count by (name) (container_last_seen{job="cadvisor",name!=""})')
        $containers = Invoke-RestMethod "http://localhost:9090/api/v1/query?query=$containerQuery" -TimeoutSec 5
        $visibleNames = @($containers.data.result | ForEach-Object { $_.metric.name })
        foreach ($name in @('dev_ops_project-app-1', 'dev_ops_project-db-1', 'mattermost', 'mattermost-postgres')) {
            if ($visibleNames -notcontains $name) { throw "cAdvisor has not discovered container: $name" }
        }
        $diskQuery = [Uri]::EscapeDataString('node_filesystem_size_bytes{job="node",mountpoint=~"/|/var/lib",fstype!~"tmpfs|overlay"}')
        $disk = Invoke-RestMethod "http://localhost:9090/api/v1/query?query=$diskQuery" -TimeoutSec 5
        if (@($disk.data.result).Count -lt 1) { throw 'Linux host disk metrics are missing.' }
        $ready = $true
    } catch { $lastFailure = $_.Exception.Message }
    if (-not $ready) { Start-Sleep -Seconds 5 }
} while (-not $ready -and [DateTime]::UtcNow -lt $deadline)
if (-not $ready) { throw "Monitoring is not ready: $lastFailure" }
$targets | Sort-Object { $_.labels.job } | ForEach-Object {
    [PSCustomObject]@{ Job = $_.labels.job; State = $_.health; Endpoint = $_.scrapeUrl }
} | Format-Table -AutoSize
Write-Host 'Grafana: healthy'
Write-Host 'Application database pg_up: 1'
Write-Host 'cAdvisor: application, application DB, Mattermost and Mattermost DB are visible'
Write-Host 'Linux host disk metrics: available'
Write-Host 'VERIFIED: all four Prometheus targets and Grafana are ready.'
