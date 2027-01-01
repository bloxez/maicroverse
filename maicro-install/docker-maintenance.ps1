# Shared by the installer and the generated update script.
$BackupRepository = "bloxez/maicro-g2a"

function Test-MaicroStorage {
    $driveRoot = [System.IO.Path]::GetPathRoot($DataDir)
    $drive = Get-PSDrive -Name $driveRoot.TrimEnd('\', ':') -ErrorAction SilentlyContinue
    if (-not $drive -or ($drive.Used + $drive.Free) -le 0) {
        Write-Warning "Could not determine disk usage for mAIcro data at $DataDir."
    } else {
        $percent = [math]::Floor(100 * $drive.Used / ($drive.Used + $drive.Free))
        if ($percent -ge 80) {
            Write-Warning "*** mAIcro data disk is $percent% full ($DataDir). Free space before continuing. ***"
        }
    }

    $dockerRoot = docker info --format '{{.DockerRootDir}}'
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Could not determine Docker's storage location."
    } elseif (Test-Path -LiteralPath $dockerRoot -PathType Container) {
        $dockerDriveRoot = [System.IO.Path]::GetPathRoot($dockerRoot)
        $dockerDrive = Get-PSDrive -Name $dockerDriveRoot.TrimEnd('\', ':') -ErrorAction SilentlyContinue
        if (-not $dockerDrive -or ($dockerDrive.Used + $dockerDrive.Free) -le 0) {
            Write-Warning "Could not determine Docker disk usage at $dockerRoot."
        } elseif ((100 * $dockerDrive.Used / ($dockerDrive.Used + $dockerDrive.Free)) -ge 80) {
            Write-Warning "*** Docker storage disk is at least 80% full ($dockerRoot). Free space before continuing. ***"
        }
    } else {
        Write-Warning "Docker storage is not accessible on this host; check Docker Desktop or the remote Docker host separately."
    }
}

function Save-MaicroPreviousImage([string]$PreviousId, [string]$NewId, [string]$PreviousName) {
    if (-not $PreviousId -or $PreviousId -eq $NewId) { return }
    if ($PreviousName -ne $Image) {
        $managedImage = if ($PreviousName -eq $PreviousId) {
            docker inspect --format='{{index .Config.Labels "org.maicro.managed-image"}}' $ContainerName
        } else { "" }
        if ($managedImage -ne $Image) {
            Write-Warning "Existing container does not use $Image; its image will not be managed."
            return
        }
    }
    $shortId = ($PreviousId -replace '^sha256:', '').Substring(0, 12)
    $tag = "${BackupRepository}:maicro-backup-$((Get-Date).ToUniversalTime().ToString('yyyyMMddHHmmss'))-$shortId"
    Write-Host "Keeping previous mAIcro image as $tag"
    docker image tag $PreviousId $tag
    if ($LASTEXITCODE -ne 0) { throw "Failed to tag the previous mAIcro image." }
}

function Invoke-MaicroImageCleanup {
    $backups = docker image ls --format '{{.Repository}}:{{.Tag}} {{.ID}}' --filter "reference=${BackupRepository}:maicro-backup-*"
    if ($LASTEXITCODE -ne 0) { throw "Could not list previous mAIcro images." }
    $seen = @{}
    $uniqueCount = 0
    $oldTags = @()
    foreach ($line in ($backups | Sort-Object -Descending)) {
        $parts = $line -split ' ', 2
        if ($parts.Count -ne 2) { continue }
        if ($seen.ContainsKey($parts[1])) {
            $oldTags += $parts[0]
        } else {
            $seen[$parts[1]] = $true
            $uniqueCount++
            if ($uniqueCount -gt 2) { $oldTags += $parts[0] }
        }
    }
    if ($oldTags.Count -eq 0) { return }

    Write-Host "Older mAIcro image backups are available for removal; the two newest backups will be kept."
    if (-not [Environment]::UserInteractive -or [Console]::IsInputRedirected) {
        Write-Host "No interactive terminal; keeping all image backups."
        return
    }
    $answer = Read-Host "Remove older mAIcro image versions? [Y/n]"
    if ($answer -notin @("", "y", "yes")) {
        Write-Host "Keeping all image backups."
        return
    }
    foreach ($tag in $oldTags) {
        docker image rm $tag
        if ($LASTEXITCODE -ne 0) { throw "Failed to remove mAIcro backup tag $tag." }
    }
}
