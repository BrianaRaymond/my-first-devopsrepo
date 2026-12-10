[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$envFile = Join-Path $PSScriptRoot '.env'
if (-not (Test-Path -LiteralPath $envFile)) { throw 'Run monitoring/prepare.ps1 first.' }
& docker exec syspulse-runner sh -c 'mkdir -p /runner/.monitoring && chmod 700 /runner/.monitoring'
if ($LASTEXITCODE -ne 0) { throw 'The registered Linux runner is not available.' }
& docker cp $envFile 'syspulse-runner:/runner/.monitoring/monitoring.env'
if ($LASTEXITCODE -ne 0) { throw 'Cannot transfer local monitoring settings.' }
& docker exec syspulse-runner chmod 600 /runner/.monitoring/monitoring.env
if ($LASTEXITCODE -ne 0) { throw 'Cannot restrict access to runner settings.' }
Write-Host 'Runner settings saved outside checkout in the persistent /runner volume; values are not printed.'
