# mAIcro Quick Start Script (Windows PowerShell)
# Usage: irm https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/run.ps1 | iex
#    or: & ([scriptblock]::Create((irm https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/run.ps1))) -DataDir "C:\maicro-data"

param(
    [string]$DataDir = "$env:USERPROFILE\maicro-data",
    [int]$Port = 4321
)

$ErrorActionPreference = "Stop"

# Configuration
$Image = "bloxez/maicro-g2a:latest"
$ContainerName = "maicro"
$ConfigTemplateUrl = if ($env:MAICRO_CONFIG_TEMPLATE_URL) {
    $env:MAICRO_CONFIG_TEMPLATE_URL
} else {
    "https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/config.platform.json"
}
$MaintenanceUrl = if ($env:MAICRO_MAINTENANCE_URL) {
    $env:MAICRO_MAINTENANCE_URL
} else {
    "https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/docker-maintenance.ps1"
}

Write-Host ""
Write-Host "  https://maicro.app | Learn more about mAIcro" -ForegroundColor Cyan
Write-Host ""

# Install Docker Desktop if not present
try {
    $null = Get-Command docker -ErrorAction Stop
} catch {
    Write-Host "Docker is not installed. Installing Docker Desktop..." -ForegroundColor Yellow
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if (-not $winget) {
        Write-Host "ERROR: Docker is not installed and winget is not available to install it." -ForegroundColor Red
        Write-Host ""
        Write-Host "Please install Docker Desktop manually from:"
        Write-Host "  https://www.docker.com/products/docker-desktop"
        Write-Host ""
        exit 1
    }

    winget install -e --id Docker.DockerDesktop --accept-source-agreements --accept-package-agreements
    if ($LASTEXITCODE -ne 0) {
        Write-Host "ERROR: Automatic Docker Desktop installation failed." -ForegroundColor Red
        Write-Host ""
        Write-Host "Please install Docker Desktop manually from:"
        Write-Host "  https://www.docker.com/products/docker-desktop"
        Write-Host ""
        exit 1
    }

    # Refresh PATH so docker.exe from the new install can be found
    $env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
        [Environment]::GetEnvironmentVariable("Path", "User")

    try {
        $null = Get-Command docker -ErrorAction Stop
        Write-Host "OK: Docker Desktop installed" -ForegroundColor Green
    } catch {
        Write-Host "Docker Desktop was installed, but a new session is required." -ForegroundColor Yellow
        Write-Host "Please sign out and back in (or restart), start Docker Desktop, then re-run this script."
        exit 1
    }
}

# Check Docker is running; start Docker Desktop and wait if not
$dockerInfo = docker info 2>&1
if ($LASTEXITCODE -ne 0) {
    Write-Host "Docker is not running. Starting Docker Desktop..." -ForegroundColor Yellow
    $dockerDesktopExe = @(
        "$env:ProgramFiles\Docker\Docker\Docker Desktop.exe",
        "$env:LocalAppData\Docker\Docker Desktop.exe"
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1

    if ($dockerDesktopExe) {
        Start-Process $dockerDesktopExe
    }

    $dockerStarted = $false
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Seconds 3
        docker info 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) {
            $dockerStarted = $true
            break
        }
    }

    if (-not $dockerStarted) {
        Write-Host "ERROR: Docker did not become ready." -ForegroundColor Red
        Write-Host ""
        Write-Host "Please start Docker Desktop manually and try again."
        Write-Host ""
        exit 1
    }
}

Write-Host "OK: Docker is running" -ForegroundColor Green

# Resolve to absolute path
$DataDir = [System.IO.Path]::GetFullPath($DataDir)
$AppDataDir = Join-Path $DataDir "data"

# Create data directory
Write-Host "Data directory: $DataDir" -ForegroundColor Yellow
if (-not (Test-Path $DataDir)) {
    New-Item -ItemType Directory -Path $DataDir -Force | Out-Null
}
if (-not (Test-Path $AppDataDir)) {
    New-Item -ItemType Directory -Path $AppDataDir -Force | Out-Null
}
if (-not (Test-Path "$DataDir\config")) {
    New-Item -ItemType Directory -Path "$DataDir\config" -Force | Out-Null
}

$maintenancePath = Join-Path $DataDir "docker-maintenance.ps1"
$maintenanceTempPath = "$maintenancePath.tmp"
try {
    Invoke-WebRequest -UseBasicParsing -Uri $MaintenanceUrl -OutFile $maintenanceTempPath
    Move-Item -Path $maintenanceTempPath -Destination $maintenancePath -Force
} catch {
    Remove-Item -LiteralPath $maintenanceTempPath -Force -ErrorAction SilentlyContinue
    Write-Host "ERROR: Failed to download Docker maintenance script from $MaintenanceUrl" -ForegroundColor Red
    exit 1
}
. $maintenancePath
Test-MaicroStorage
Invoke-MaicroImageCleanup

# Create platform config file from published template
$configPath = Join-Path (Join-Path $DataDir "config") "config.platform.json"
Write-Host "Downloading platform config template..." -ForegroundColor Yellow
try {
        Invoke-WebRequest -UseBasicParsing -Uri $ConfigTemplateUrl -OutFile $configPath
} catch {
        Write-Host "ERROR: Failed to download config template from $ConfigTemplateUrl" -ForegroundColor Red
        exit 1
}

# Create update script
$updateScript = @'
# mAIcro Update Script - Pull latest image and restart container

$ErrorActionPreference = "Stop"

$Image = "bloxez/maicro-g2a:latest"
$ContainerName = "maicro"
$DataDir = $PSScriptRoot
$Port = if ($env:MAICRO_PORT) { $env:MAICRO_PORT } else { 4321 }
$AppDataDir = Join-Path $PSScriptRoot "data"
$ConfigPath = Join-Path (Join-Path $PSScriptRoot "config") "config.platform.json"
$ConfigTemplateUrl = if ($env:MAICRO_CONFIG_TEMPLATE_URL) {
    $env:MAICRO_CONFIG_TEMPLATE_URL
} else {
    "https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/config.platform.json"
}
$MaintenanceUrl = if ($env:MAICRO_MAINTENANCE_URL) {
    $env:MAICRO_MAINTENANCE_URL
} else {
    "https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/docker-maintenance.ps1"
}
$maintenancePath = Join-Path $DataDir "docker-maintenance.ps1"
if (-not (Test-Path $maintenancePath)) {
    $maintenanceTempPath = "$maintenancePath.tmp"
    try {
        Invoke-WebRequest -UseBasicParsing -Uri $MaintenanceUrl -OutFile $maintenanceTempPath
        Move-Item -Path $maintenanceTempPath -Destination $maintenancePath -Force
    } catch {
        Remove-Item -LiteralPath $maintenanceTempPath -Force -ErrorAction SilentlyContinue
        Write-Host "ERROR: Failed to download Docker maintenance script from $MaintenanceUrl" -ForegroundColor Red
        exit 1
    }
}
. $maintenancePath
Test-MaicroStorage
Invoke-MaicroImageCleanup

Write-Host "Checking for updates..."

# Sync config template on every update to keep schema changes aligned
$tmpConfigPath = "$ConfigPath.tmp"
$configChanged = $false
Write-Host "Syncing platform config template..."
try {
    Invoke-WebRequest -UseBasicParsing -Uri $ConfigTemplateUrl -OutFile $tmpConfigPath
} catch {
    Write-Host "ERROR: Failed to download config template from $ConfigTemplateUrl" -ForegroundColor Red
    exit 1
}

if ((Test-Path $ConfigPath) -and (Get-FileHash $ConfigPath).Hash -eq (Get-FileHash $tmpConfigPath).Hash) {
    Remove-Item -Path $tmpConfigPath -Force
} else {
    Move-Item -Path $tmpConfigPath -Destination $ConfigPath -Force
    $configChanged = $true
}

# Get current image digest
$currentDigest = docker inspect --format='{{.Image}}' $ContainerName 2>$null
if (-not $currentDigest) { $currentDigest = "" }
$currentImage = docker inspect --format='{{.Config.Image}}' $ContainerName 2>$null

# Pull latest
Write-Host "Pulling latest image..."
docker pull $Image
if ($LASTEXITCODE -ne 0) { throw "Failed to pull the mAIcro image." }

# Get new image digest
$newDigest = docker inspect --format='{{.Id}}' $Image 2>$null
if ($LASTEXITCODE -ne 0 -or -not $newDigest) { throw "Could not inspect the pulled mAIcro image." }
Write-Host "Checking the migration pack in the target image..."
docker run --rm --network none --entrypoint deno $newDigest run --allow-read=/app/migrations /app/migrate.ts --check /app/migrations
if ($LASTEXITCODE -ne 0) { throw "The target image's migration pack could not be validated; the existing container was not stopped." }
Test-MaicroStorage
Save-MaicroPreviousImage $currentDigest $newDigest $currentImage

function Invoke-MaicroMigrations {
    docker exec $ContainerName maicro-migrate
    if ($LASTEXITCODE -ne 0) { throw "Instance migrations failed. Fix the reported errors and retry the update." }
}

$environmentChanged = $false
if ($currentDigest) {
    $containerEnv = docker inspect --format='{{range .Config.Env}}{{println .}}{{end}}' $ContainerName
    if ($LASTEXITCODE -ne 0) { throw "Could not read the existing container environment." }
    $entry = $containerEnv | Where-Object { $_ -clike "OPENROUTER_API_KEY=*" } | Select-Object -First 1
    $existingOpenRouterKey = if ($entry) { $entry.Substring("OPENROUTER_API_KEY=".Length) } else { "" }
    if (Test-Path Env:OPENROUTER_API_KEY) {
        $environmentChanged = $env:OPENROUTER_API_KEY -cne $existingOpenRouterKey
    } elseif ($entry) {
        $env:OPENROUTER_API_KEY = $existingOpenRouterKey
    }
    $containerEnv = $null
    $entry = $null
    $existingOpenRouterKey = $null
}

if ($currentDigest -eq $newDigest) {
    if ($configChanged -or $environmentChanged) {
        Write-Host "OK: Image unchanged, but configuration changed. Restarting container..." -ForegroundColor Green
    } else {
        Invoke-MaicroMigrations
        Write-Host "OK: Already on latest version" -ForegroundColor Green
        exit 0
    }
}

Write-Host "New version available, updating..." -ForegroundColor Yellow

# Stop and remove old container
docker stop $ContainerName 2>$null | Out-Null
docker rm $ContainerName 2>$null | Out-Null

# Get OpenRouter API key from environment if set
$OpenRouterKey = $env:OPENROUTER_API_KEY

# Restart with same settings
Write-Host "Starting updated container..."
$dockerArgs = @(
    "run", "-d",
    "--name", $ContainerName,
    "--label", "org.maicro.managed-image=$Image",
    "-p", "${Port}:3456",
    "-v", "${PSScriptRoot}:/app/runtime/userdata",
    "-v", "${AppDataDir}:/app/data",
    "-e", "CONFIG_PATH=/app/runtime/userdata/config/config.platform.json",
    "--restart", "unless-stopped"
)

if ($OpenRouterKey) {
    $dockerArgs += @("-e", "OPENROUTER_API_KEY")
}

# Add authentication and root management variables
$DockerAdminKey = if ($env:MAICRO_ADMIN_KEY) { $env:MAICRO_ADMIN_KEY } else { "" }
$DockerJwtSigningKey = if ($env:JWT_SECRET_INTERNAL_SIGNING_KEY) {
    $env:JWT_SECRET_INTERNAL_SIGNING_KEY
} elseif ($env:MAICRO_UNI_SECRET) {
    $env:MAICRO_UNI_SECRET
} else {
    "maicro-first-boot"
}
$DockerRootInstance = if ($env:ROOT_INSTANCE) { $env:ROOT_INSTANCE } else { "root" }
$DockerRootKey = if ($env:ROOT_KEY) { $env:ROOT_KEY } else { "rootg2a" }

if ($DockerAdminKey) { $dockerArgs += @("-e", "MAICRO_ADMIN_KEY=$DockerAdminKey") }
if ($DockerJwtSigningKey) { $dockerArgs += @("-e", "JWT_SECRET_INTERNAL_SIGNING_KEY=$DockerJwtSigningKey") }
if ($DockerRootInstance) { $dockerArgs += @("-e", "ROOT_INSTANCE=$DockerRootInstance") }
if ($DockerRootKey) { $dockerArgs += @("-e", "ROOT_KEY=$DockerRootKey") }

$dockerArgs += $newDigest
docker @dockerArgs | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Failed to start the updated mAIcro container." }

$ready = $false
for ($i = 0; $i -lt 300; $i++) {
    docker exec $ContainerName test -f /app/data/canvas/ready 2>$null
    if ($LASTEXITCODE -eq 0) {
        try {
            $health = Invoke-WebRequest -UseBasicParsing -Uri "http://localhost:${Port}/health"
            if ($health.StatusCode -eq 200) { $ready = $true; break }
        } catch { }
    }
    Start-Sleep -Seconds 1
}
if ($ready) {
    Invoke-MaicroMigrations
    Write-Host "OK: Update complete!" -ForegroundColor Green
    Write-Host "mAIcro: http://localhost:${Port}/ide" -ForegroundColor Cyan
    Invoke-MaicroImageCleanup
    Test-MaicroStorage
} else {
    Write-Host "ERROR: Failed to start updated container" -ForegroundColor Red
    docker logs $ContainerName
    exit 1
}
'@

$updateScriptPath = Join-Path $DataDir "update.ps1"
Set-Content -Path $updateScriptPath -Value $updateScript -Force

# Create remove script
$removeScript = @'
# mAIcro Remove Script - Remove container and optionally remove persisted data

$ErrorActionPreference = "Stop"

$ContainerName = "maicro"
$DataDir = $PSScriptRoot

Write-Host "WARNING: This will remove the mAIcro container: $ContainerName" -ForegroundColor Yellow
$confirmContainer = Read-Host "Remove container now? [y/N]"

if ($confirmContainer -notin @("y", "Y", "yes", "YES")) {
    Write-Host "Cancelled."
    exit 0
}

Write-Host "Stopping and removing container..."
docker stop $ContainerName 2>$null | Out-Null
docker rm $ContainerName 2>$null | Out-Null

Write-Host "OK: Container removed (or was not present)." -ForegroundColor Green
Write-Host ""
Write-Host "Persisted data directory: $DataDir"
$confirmData = Read-Host "Also remove persisted data from host? [y/N]"

if ($confirmData -in @("y", "Y", "yes", "YES")) {
    Write-Host "Removing persisted data..."
    Get-ChildItem -Path $DataDir -Force |
        Where-Object { $_.Name -notin @("update.ps1", "remove.ps1") } |
        Remove-Item -Recurse -Force
    Write-Host "OK: Persisted data removed." -ForegroundColor Green
} else {
    Write-Host "Data kept at: $DataDir"
}
'@

$removeScriptPath = Join-Path $DataDir "remove.ps1"
Set-Content -Path $removeScriptPath -Value $removeScript -Force

# Pull latest image
$currentDigest = docker inspect --format='{{.Image}}' $ContainerName 2>$null
$currentImage = docker inspect --format='{{.Config.Image}}' $ContainerName 2>$null
Write-Host "Pulling mAIcro image..." -ForegroundColor Yellow
docker pull $Image
if ($LASTEXITCODE -ne 0) { throw "Failed to pull the mAIcro image." }
$newDigest = docker inspect --format='{{.Id}}' $Image
if ($LASTEXITCODE -ne 0 -or -not $newDigest) { throw "Could not inspect the pulled mAIcro image." }
Test-MaicroStorage
Save-MaicroPreviousImage $currentDigest $newDigest $currentImage

# Stop and remove existing container if it exists
$existing = docker ps -aq -f "name=$ContainerName" 2>$null
if (-not (Test-Path Env:OPENROUTER_API_KEY) -and $existing) {
    $containerEnv = docker inspect --format='{{range .Config.Env}}{{println .}}{{end}}' $ContainerName
    if ($LASTEXITCODE -ne 0) { throw "Could not read the existing container environment." }
    $entry = $containerEnv | Where-Object { $_ -clike "OPENROUTER_API_KEY=*" } | Select-Object -First 1
    if ($entry) { $env:OPENROUTER_API_KEY = $entry.Substring("OPENROUTER_API_KEY=".Length) }
    $containerEnv = $null
    $entry = $null
}

$createMv = Read-Host "Would you like to create a maicroverse instance now? [Y/n]"
if (([string]::IsNullOrWhiteSpace($createMv) -or $createMv -in @("y", "Y", "yes", "YES")) -and -not $env:OPENROUTER_API_KEY) {
    $openRouterSecureKey = Read-Host "Enter OPENROUTER_API_KEY (optional, input hidden)" -AsSecureString
    $openRouterKeyPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($openRouterSecureKey)
    try {
        $env:OPENROUTER_API_KEY = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($openRouterKeyPointer)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($openRouterKeyPointer)
        $openRouterSecureKey.Dispose()
    }
    if ($env:OPENROUTER_API_KEY) {
        Write-Host "OPENROUTER_API_KEY received (not validated)."
    } else {
        Write-Host "No OPENROUTER_API_KEY entered; continuing without it."
    }
}

if ($existing) {
    Write-Host "Stopping existing mAIcro container..." -ForegroundColor Yellow
    docker stop $ContainerName 2>$null | Out-Null
    docker rm $ContainerName 2>$null | Out-Null
}

# Get OpenRouter API key from environment if set
$OpenRouterKey = $env:OPENROUTER_API_KEY

# Run container
Write-Host "Starting mAIcro..." -ForegroundColor Yellow
$dockerArgs = @(
    "run", "-d",
    "--name", $ContainerName,
    "-p", "${Port}:3456",
    "-v", "${DataDir}:/app/runtime/userdata",
    "-v", "${AppDataDir}:/app/data",
    "-e", "CONFIG_PATH=/app/runtime/userdata/config/config.platform.json",
    "--restart", "unless-stopped"
)

if ($OpenRouterKey) {
    $dockerArgs += @("-e", "OPENROUTER_API_KEY")
}

# Add authentication and root management variables
$DockerAdminKey = if ($env:MAICRO_ADMIN_KEY) { $env:MAICRO_ADMIN_KEY } else { "" }
$DockerJwtSigningKey = if ($env:JWT_SECRET_INTERNAL_SIGNING_KEY) {
    $env:JWT_SECRET_INTERNAL_SIGNING_KEY
} elseif ($env:MAICRO_UNI_SECRET) {
    $env:MAICRO_UNI_SECRET
} else {
    "maicro-first-boot"
}
$DockerRootInstance = if ($env:ROOT_INSTANCE) { $env:ROOT_INSTANCE } else { "root" }
$DockerRootKey = if ($env:ROOT_KEY) { $env:ROOT_KEY } else { "rootg2a" }

if ($DockerAdminKey) { $dockerArgs += @("-e", "MAICRO_ADMIN_KEY=$DockerAdminKey") }
if ($DockerJwtSigningKey) { $dockerArgs += @("-e", "JWT_SECRET_INTERNAL_SIGNING_KEY=$DockerJwtSigningKey") }
if ($DockerRootInstance) { $dockerArgs += @("-e", "ROOT_INSTANCE=$DockerRootInstance") }
if ($DockerRootKey) { $dockerArgs += @("-e", "ROOT_KEY=$DockerRootKey") }

$dockerArgs += $Image

docker @dockerArgs | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Failed to start the mAIcro container." }

# Wait for startup: poll the health endpoint instead of a fixed sleep so the
# maicroverse prompt below doesn't race the backend's actual readiness.
Write-Host "Waiting for mAIcro to start..." -ForegroundColor Yellow
$healthy = $false
for ($i = 0; $i -lt 30; $i++) {
    try {
        $healthResponse = Invoke-WebRequest -UseBasicParsing -Uri "http://localhost:${Port}/health" -TimeoutSec 2
        if ($healthResponse.StatusCode -eq 200) {
            $healthy = $true
            break
        }
    } catch {
        # not ready yet
    }
    Start-Sleep -Seconds 2
}

# Check if running
$running = docker ps -q -f "name=$ContainerName"
if ($running -and -not $healthy) {
    Write-Host "WARNING: Container is running but health check did not pass in time. Continuing anyway..." -ForegroundColor Yellow
}
if ($running) {
    Invoke-MaicroImageCleanup
    Test-MaicroStorage
    Write-Host ""
    Write-Host "OK: mAIcro is running!" -ForegroundColor Green
    Write-Host ""
    Write-Host "  IDE:      " -NoNewline; Write-Host "http://localhost:${Port}/ide" -ForegroundColor Cyan
    Write-Host "  GraphQL:  " -NoNewline; Write-Host "http://localhost:${Port}/graphql" -ForegroundColor Cyan
    Write-Host "  Data:     $DataDir"
    Write-Host "  DB Data:  $AppDataDir"
    Write-Host ""
    Write-Host "Commands:" -ForegroundColor White
    Write-Host "  Update:  " -NoNewline; Write-Host "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$DataDir\update.ps1`"" -ForegroundColor Yellow
    Write-Host "  Remove:  " -NoNewline; Write-Host "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$DataDir\remove.ps1`"" -ForegroundColor Yellow
    Write-Host "  Stop:    " -NoNewline; Write-Host "docker stop maicro" -ForegroundColor Yellow
    Write-Host "  Start:   " -NoNewline; Write-Host "docker start maicro" -ForegroundColor Yellow
    Write-Host "  Logs:    " -NoNewline; Write-Host "docker logs -f maicro" -ForegroundColor Yellow
    Write-Host "  Force Remove: " -NoNewline; Write-Host "docker rm -f maicro" -ForegroundColor Yellow
    Write-Host ""

    if ([string]::IsNullOrWhiteSpace($createMv) -or $createMv -in @("y", "Y", "yes", "YES")) {
        docker exec -i $ContainerName bash -lc 'curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/create-mv.sh -o /tmp/create-mv.sh && bash /tmp/create-mv.sh'
        if ($LASTEXITCODE -ne 0) { throw "mAIcroverse setup failed." }
    } else {
        Write-Host "mAIcroverse instance setup skipped. You can create one later with:"
        Write-Host "  docker exec -it maicro bash -lc 'curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/create-mv.sh | bash'" -ForegroundColor Yellow
    }
} else {
    Write-Host "ERROR: Failed to start mAIcro" -ForegroundColor Red
    Write-Host "Check logs with: docker logs $ContainerName"
    exit 1
}
