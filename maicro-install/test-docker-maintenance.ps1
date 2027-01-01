param([switch]$Interactive, [switch]$Update, [switch]$PackFail, [switch]$MigrationFail, [switch]$Unchanged)

$ErrorActionPreference = "Stop"
$DataDir = (Get-Location).Path
$Image = "bloxez/maicro-g2a:latest"
$ContainerName = "maicro"
$script:actions = @()
$script:usage = 79

function Get-PSDrive {
    param($Name, $ErrorAction)
    [pscustomobject]@{ Used = $script:usage; Free = 100 - $script:usage }
}

function docker {
    param([Parameter(ValueFromRemainingArguments = $true)]$Arguments)
    $global:LASTEXITCODE = 0
    switch -Wildcard ("$($Arguments[0]) $($Arguments[1])") {
        "info --format" { return $DataDir }
        "image ls" {
            if ($Arguments -notcontains "reference=bloxez/maicro-g2a:maicro-backup-*") {
                throw "Image list must be restricted to mAIcro backups."
            }
            return @(
                "bloxez/maicro-g2a:maicro-backup-20260104000000-dddd dddd",
                "bloxez/maicro-g2a:maicro-backup-20260103000000-cccc cccc",
                "bloxez/maicro-g2a:maicro-backup-20260102000000-cccc cccc",
                "bloxez/maicro-g2a:maicro-backup-20260101000000-bbbb bbbb"
            )
        }
        "image rm" { $script:actions += "rm $($Arguments[2])" }
        "image tag" { $script:actions += "tag $($Arguments[2]) $($Arguments[3])" }
        "inspect --format={{.Image}}" { return "sha256:aaaaaaaaaaaa0000" }
        "inspect --format={{.Config.Image}}" { return $Image }
        'inspect --format={{index .Config.Labels "org.maicro.managed-image"}}' { return $Image }
        "inspect --format={{.Id}}" { if ($Unchanged) { return "sha256:aaaaaaaaaaaa0000" }; return "sha256:bbbbbbbbbbbb0000" }
        "inspect --format={{range .Config.Env}}{{println .}}{{end}}" { return "OPENROUTER_API_KEY=synthetic-existing" }
        "pull *" { $script:actions += "pull" }
        "stop *" { $script:actions += "stop" }
        "rm *" { $script:actions += "container rm" }
        "run --rm" {
            $script:actions += "preflight"
            if ($PackFail) { $global:LASTEXITCODE = 1 }
            return
        }
        "run *" {
            if ($Arguments -contains "OPENROUTER_API_KEY=synthetic-existing" -or $env:OPENROUTER_API_KEY -ne "synthetic-existing") {
                throw "Updater did not pass the preserved API key through the environment."
            }
            if ($Arguments -notcontains "OPENROUTER_API_KEY") { throw "Missing container API key environment option." }
            if ($Arguments -notcontains "org.maicro.managed-image=$Image" -or $Arguments[-1] -ne "sha256:bbbbbbbbbbbb0000") {
                throw "Updater did not pin the validated image."
            }
            $script:actions += "run"
            return "container-id"
        }
        "exec maicro" {
            if ($Arguments[2] -eq "maicro-migrate") {
                $script:actions += "migrate"
                if ($MigrationFail) { $global:LASTEXITCODE = 1 }
            }
            return
        }
        "ps -q" { return "container-id" }
        default { throw "Unexpected Docker command: $Arguments" }
    }
}

function Read-Host { param($Prompt) return $script:answer }
function Start-Sleep { param($Seconds) }
function Invoke-WebRequest {
    param([switch]$UseBasicParsing, $Uri, $OutFile)
    if (-not $OutFile) { return [pscustomobject]@{ StatusCode = 200 } }
    [System.IO.File]::WriteAllText($OutFile, "test")
}

. "$PSScriptRoot/docker-maintenance.ps1"

if ($Update) {
    $tempDir = Join-Path ([System.IO.Path]::GetTempPath()) "maicro-update-test-$([guid]::NewGuid())"
    $configDir = Join-Path $tempDir "config"
    $dataPath = Join-Path $tempDir "data"
    $configPath = Join-Path $configDir "config.platform.json"
    $helperPath = Join-Path $tempDir "docker-maintenance.ps1"
    $updatePath = Join-Path $tempDir "update.ps1"
    $previousOpenRouterKey = [Environment]::GetEnvironmentVariable("OPENROUTER_API_KEY", "Process")
    try {
        Remove-Item Env:OPENROUTER_API_KEY -ErrorAction SilentlyContinue
        New-Item -ItemType Directory -Path $configDir, $dataPath -Force | Out-Null
        [System.IO.File]::WriteAllText($configPath, "test")
        Copy-Item "$PSScriptRoot/docker-maintenance.ps1" $helperPath
        $installer = [System.IO.File]::ReadAllText("$PSScriptRoot/run.ps1")
        $match = [regex]::Match($installer, '(?s)\$updateScript = @''\r?\n(.*?)\r?\n''@')
        if (-not $match.Success) { throw "Could not extract generated update script." }
        [System.IO.File]::WriteAllText($updatePath, $match.Groups[1].Value)
        $failure = $null
        try { . $updatePath } catch { $failure = $_ }
        if ($PackFail) {
            if (-not $failure -or "$failure" -notmatch "migration pack could not be validated" -or
                $script:actions -contains "stop") { throw "Invalid pack did not stop the update safely." }
            return
        }
        if ($MigrationFail) {
            if (-not $failure -or "$failure" -notmatch "Instance migrations failed" -or
                $script:actions -notcontains "migrate") { throw "Migration failure was not reported." }
            if ($Unchanged -and $script:actions -contains "stop") { throw "Unchanged image was restarted." }
            return
        }
        if ($failure) { throw $failure }
        if ($script:actions -notcontains "pull" -or $script:actions -notcontains "run" -or
            $script:actions -notcontains "preflight" -or $script:actions -notcontains "migrate" -or
            -not ($script:actions | Where-Object { $_ -like "tag sha256:aaaaaaaaaaaa0000 *" }) -or
            ($script:actions | Where-Object { $_ -like "rm bloxez/*" })) {
            throw "Generated updater did not retain the old image and start without cleanup."
        }
    } finally {
        [Environment]::SetEnvironmentVariable("OPENROUTER_API_KEY", $previousOpenRouterKey, "Process")
        Remove-Item -LiteralPath $updatePath, $helperPath, $configPath -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $configDir, $dataPath, $tempDir -Force -ErrorAction SilentlyContinue
    }
} elseif ($Interactive) {
    $script:answer = "n"
    Invoke-MaicroImageCleanup
    if ($script:actions.Count -ne 0) { throw "Declining removed an image." }
    $script:answer = ""
    Invoke-MaicroImageCleanup
    if ($script:actions.Count -ne 2 -or
        ($script:actions -join "`n") -notmatch '20260102000000-cccc' -or
        ($script:actions -join "`n") -notmatch '20260101000000-bbbb') {
        throw "Cleanup did not retain the two newest distinct images."
    }
} else {
    $warnings = @(Test-MaicroStorage 3>&1)
    if ($warnings.Count -ne 0) { throw "Unexpected warning below 80%." }
    $script:usage = 80
    $warnings = @(Test-MaicroStorage 3>&1)
    if ($warnings.Count -ne 2) { throw "Missing warnings at 80%." }
    Invoke-MaicroImageCleanup
    if ($script:actions.Count -ne 0) { throw "Non-interactive cleanup removed an image." }
    Save-MaicroPreviousImage "sha256:aaaaaaaaaaaa0000" "sha256:bbbbbbbbbbbb0000" $Image
    if ($script:actions.Count -ne 1 -or $script:actions[0] -notmatch '^tag sha256:aaaaaaaaaaaa0000 bloxez/maicro-g2a:maicro-backup-') {
        throw "Previous image was not backed up."
    }
    Save-MaicroPreviousImage "sha256:aaaaaaaaaaaa0000" "sha256:aaaaaaaaaaaa0000" $Image
    if ($script:actions.Count -ne 1) { throw "Unchanged image was backed up." }
    Save-MaicroPreviousImage "sha256:aaaaaaaaaaaa0000" "sha256:bbbbbbbbbbbb0000" "sha256:aaaaaaaaaaaa0000"
    if ($script:actions.Count -ne 2) { throw "Pinned managed image was not backed up." }
}

Write-Host "Docker maintenance PowerShell tests passed."
