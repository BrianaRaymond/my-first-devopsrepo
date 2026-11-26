param(
    [switch]$CheckOnly
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$taskRepository = 'BrianaRaymond/my-first-devopsrepo'
$taskRunnerName = 'syspulse-lab'
$taskProjectPath = Split-Path -Parent $PSScriptRoot

# Read the existing GitHub login from Git Credential Manager in memory.
$taskOldGcmInteractive = $env:GCM_INTERACTIVE
$taskOldGitPrompt = $env:GIT_TERMINAL_PROMPT
try {
    $env:GCM_INTERACTIVE = 'Never'
    $env:GIT_TERMINAL_PROMPT = '0'
    $taskCredentialInput = "protocol=https`nhost=github.com`nusername=BrianaRaymond`n`n"
    $taskCredentialLines = $taskCredentialInput | git credential fill
    if ($LASTEXITCODE -ne 0) { throw 'GitHub login was not found in Git Credential Manager.' }
} finally {
    $env:GCM_INTERACTIVE = $taskOldGcmInteractive
    $env:GIT_TERMINAL_PROMPT = $taskOldGitPrompt
}
$taskPasswordLine = @($taskCredentialLines | Where-Object { $_.StartsWith('password=') })
if ($taskPasswordLine.Count -ne 1) { throw 'Cannot read the saved GitHub credential.' }
$taskGithubToken = $taskPasswordLine[0].Substring('password='.Length)
$taskHeaders = @{
    Authorization = "Bearer $taskGithubToken"
    Accept = 'application/vnd.github+json'
    'User-Agent' = 'syspulse-practice5'
}
$taskApi = "https://api.github.com/repos/$taskRepository"
$taskAccount = Invoke-RestMethod -Uri 'https://api.github.com/user' -Headers $taskHeaders
if ($taskAccount.login -ne 'BrianaRaymond') { throw 'The saved GitHub login belongs to a different account.' }
$taskRepoInfo = Invoke-RestMethod -Uri $taskApi -Headers $taskHeaders
if (-not $taskRepoInfo.permissions.admin) { throw 'Repository administration permission is required.' }
Write-Host "GitHub account: $($taskAccount.login)"
Write-Host "Repository: $taskRepository"

if ($CheckOnly) {
    Write-Host 'Preflight passed. No runner was registered.'
    exit 0
}

Push-Location $taskProjectPath
try {
    docker compose -f infra/compose.yaml up -d --build runner
    if ($LASTEXITCODE -ne 0) { throw 'Cannot start the runner container.' }

    docker exec syspulse-runner test -f /runner/.configured
    $taskAlreadyConfigured = ($LASTEXITCODE -eq 0)
    if (-not $taskAlreadyConfigured) {
        $taskRegistration = Invoke-RestMethod -Method Post -Uri "$taskApi/actions/runners/registration-token" -Headers $taskHeaders
        if ($taskRegistration.token -notmatch '^[A-Za-z0-9_.-]+$') { throw 'Unexpected runner registration token format.' }
        $taskConfigureShell = @"
set -euo pipefail
cd /runner
./config.sh --unattended --url 'https://github.com/$taskRepository' --token '$($taskRegistration.token)' --name '$taskRunnerName' --labels syspulse-lab --work _work
touch .configured
"@
        # Send the short-lived registration token over stdin, not command arguments.
        $taskProcessInfo = New-Object System.Diagnostics.ProcessStartInfo
        $taskProcessInfo.FileName = 'docker'
        $taskProcessInfo.Arguments = 'exec -i syspulse-runner bash -s'
        $taskProcessInfo.UseShellExecute = $false
        $taskProcessInfo.RedirectStandardInput = $true
        $taskProcess = New-Object System.Diagnostics.Process
        $taskProcess.StartInfo = $taskProcessInfo
        [void]$taskProcess.Start()
        $taskProcess.StandardInput.Write($taskConfigureShell.Replace("`r`n", "`n") + "`n")
        $taskProcess.StandardInput.Close()
        $taskProcess.WaitForExit()
        if ($taskProcess.ExitCode -ne 0) { throw 'GitHub runner registration failed.' }
    } else {
        Write-Host 'The existing runner registration will be reused.'
    }

    for ($taskAttempt = 0; $taskAttempt -lt 30; $taskAttempt++) {
        $taskRunnerList = Invoke-RestMethod -Uri "$taskApi/actions/runners" -Headers $taskHeaders
        $taskRunner = @($taskRunnerList.runners | Where-Object { $_.name -eq $taskRunnerName })
        if ($taskRunner.Count -eq 1 -and $taskRunner[0].status -eq 'online') {
            Write-Host "Runner: $taskRunnerName"
            Write-Host "Status: $($taskRunner[0].status)"
            Write-Host "Labels: $(($taskRunner[0].labels | ForEach-Object { $_.name }) -join ', ')"
            Write-Host 'READY: the self-hosted Linux runner is connected to GitHub.'
            exit 0
        }
        Start-Sleep -Seconds 2
    }
    throw 'Runner did not come online. Check: docker logs --tail 30 syspulse-runner'
} finally {
    Pop-Location
}
