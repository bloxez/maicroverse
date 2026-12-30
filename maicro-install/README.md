# mAIcro

Learn to build with AI, create prototypes and explore your ideas all in your own local environment.

## Prerequisites

- Docker — installed automatically by the install script if missing:
  - **Linux / WSL**: Docker Engine via [get.docker.com](https://get.docker.com)
  - **macOS**: [Docker Desktop](https://www.docker.com/products/docker-desktop) via Homebrew (requires [Homebrew](https://brew.sh))
  - **Windows**: [Docker Desktop](https://www.docker.com/products/docker-desktop) via winget
- If automatic installation isn't possible, install [Docker Desktop](https://www.docker.com/products/docker-desktop) manually and re-run the script

## Quick Start

### Windows (PowerShell)

```powershell
irm https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/run.ps1 | iex
```

With custom data directory:

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/run.ps1))) -DataDir "D:\maicro-data"
```

### Windows (WSL)

If you use Windows Subsystem for Linux:

```bash
curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/run.sh | sh
```

To store data on your Windows drive instead of WSL:

```bash
curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/run.sh | sh -s -- /mnt/c/Users/YourUsername/maicro-data
```

> **Note:** Requires Docker Desktop with "Use the WSL 2 based engine" enabled in Settings → General.

### macOS / Linux

```bash
curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/run.sh | sh
```

With custom data directory:

```bash
curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/run.sh | sh -s -- ~/my-maicro-data
```

## What Gets Installed

The script:
1. Pulls the mAIcro Docker image
2. Creates a data directory (default: `~/maicro-data` or `%USERPROFILE%\maicro-data`)
3. Starts the container with persistent storage
4. Creates the `maicro` practice instance
5. Optionally creates the mAIcroverse learning instance and registers an environment-backed OpenRouter API key

New instances have descriptions explaining their purpose. Existing instance descriptions are preserved.

The installer and generated update script warn when a visible data or Docker
filesystem is at least 80% full. Docker Desktop or a remote Docker daemon may
store images on a filesystem that is not visible to the host; check that
storage separately when warned.

On upgrades, the previous mAIcro image is saved under a `maicro-backup-*` tag.
When more than two distinct previous images exist, an interactive installer or
update offers to remove older backup tags while keeping the two newest images.
Non-interactive runs keep all backups. Only these explicitly managed tags are
eligible; older untagged images from before this feature and other Docker
images are not removed. PostgreSQL and project data are never removed.
To automatically confirm removal, including in non-interactive runs, use
`~/maicro-data/update.sh -y` (or `--yes`).

The installed `update.sh` downloads the current updater and maintenance script
on every run, checks their shell syntax, and stops if either download fails.
These scripts are trusted from the published mAIcroverse repository over HTTPS.
Existing installations must rerun the installer once to receive this bootstrap.
The installer preserves the data directory.

## Access

After installation:

| Service | URL |
|---------|-----|
| IDE | http://localhost:4321/ide |
| Canvas | http://localhost:4321/canvas |
| GraphQL Playground | http://localhost:4321/graphql |

To display the current Canvas instance admin key and initial demo and agent account details, run:

```bash
docker exec maicro canvas-credentials
```

The command displays secrets; store them securely. Account passwords are the initial passwords and may have changed.
The command is included in the Docker image, so updating the image installs it while preserving the mounted data.

## Managing mAIcro

```bash
# Stop
docker stop maicro

# Start
docker start maicro

# View logs
docker logs -f maicro

# Guided remove (asks for confirmation, optional data wipe)
~/maicro-data/remove.sh

# Remove completely
docker rm -f maicro
```

Choosing to remove persisted data also deletes the data directory and its maintenance scripts.
The Docker image is not removed.

Windows PowerShell:

```powershell
# Update to the latest mAIcro version
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\maicro-data\update.ps1"

# Guided remove (asks for confirmation, optional data wipe)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\maicro-data\remove.ps1"
```

`-ExecutionPolicy Bypass` applies only to this PowerShell process, so Windows can run the downloaded maintenance scripts without changing your system-wide execution policy.

Create the mAIcroverse learning instance later, after skipping it during installation:

```powershell
docker exec -it maicro bash -lc 'curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/create-mv.sh | bash'
```

The setup imports course scripts, sample extensions, and file-storage data into the learning instance.

## Configuration

### Environment Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `MAICRO_PORT` | Host port to expose mAIcro on | 4321 |
| `OPENROUTER_API_KEY` | Container environment key for OpenRouter models (optional) | - |
| `MAICRO_ADMIN_KEY` | Admin API key for this project | - |
| `ROOT_INSTANCE` | Root control-plane identifier for multi-project management (optional) | - |
| `ROOT_KEY` | Root control-plane key for multi-project management (optional) | - |

### Using Environment Variables

Set environment variables before running the installation script:

**Linux/macOS:**
```bash
export MAICRO_ADMIN_KEY="my-secure-admin-key"
export MAICRO_PORT=8080

curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/run.sh | sh
```

**Windows (PowerShell):**
```powershell
$env:MAICRO_ADMIN_KEY = "my-secure-admin-key"
$env:MAICRO_PORT = "8080"

irm https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/run.ps1 | iex
```

If you choose to create the learning instance and no OpenRouter key is already set, the installer offers a hidden, optional prompt before starting the container. After you press Enter, it confirms whether a value was received; it does not validate the key. The key stays in the container environment; the instance stores only its environment-backed reference. Docker administrators can inspect container environment variables, so protect access to the Docker daemon.

The generated update script preserves the key from the existing container unless `OPENROUTER_API_KEY` is supplied in the update process environment. To change it, set that variable and run the update script; it recreates the container even if the image is unchanged. Re-run the installer to receive the updated maintenance script. If the learning instance was created without a key, run the setup command again after configuring the container environment to register the reference.

Older mAIcroverse setups stored the OpenRouter value in instance settings. After updating and setting the container variable, run the setup command again to replace that stored value with an environment reference. Existing backups and exports are not changed.

### Admin Authentication

mAIcro uses `project:key` format for admin authentication:

- The `X-MAICRO-ADMIN-KEY` header expects: `<schema>:<MAICRO_ADMIN_KEY>` where `<schema>` is the `Database.schema` value in config (default: `maicro`)
- Example: `maicro:my-secure-admin-key`

### Root Control-Plane (Optional)

For multi-project deployments, set `ROOT_INSTANCE` and `ROOT_KEY` to manage multiple mAIcro instances:

```bash
export ROOT_INSTANCE="root"
export ROOT_KEY="root-secure-key"
export MAICRO_ADMIN_KEY="instance1-key"

curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/run.sh | sh
```

### Custom Port

macOS/Linux:
```bash
MAICRO_PORT=8080 curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/run.sh | sh
```

Windows:
```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/run.ps1))) -Port 8080
```

## Data Persistence

All data is stored in your specified data directory using two mounts:
- `<DataDir> -> /app/runtime/userdata` (projects, config, chains, types)
- `<DataDir>/data -> /app/data` (PostgreSQL and service data)

This means PostgreSQL is persisted on the host under:
- Linux/macOS: `~/maicro-data/data/postgres` (or your custom `DataDir`)
- Windows: `%USERPROFILE%\maicro-data\data\postgres` (or your custom `DataDir`)

To reset, stop the container and delete the data directory.

## License

[PolyForm Noncommercial 1.0.0](LICENSE) - Free for non-commercial use.
