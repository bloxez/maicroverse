#!/bin/sh

# mAIcro Quick Start Script (macOS / Linux / WSL)
# Usage: curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/run.sh | sh
#    or: curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/run.sh | sh -s -- /path/to/data

set -e

# Configuration
IMAGE="bloxez/maicro-g2a:latest"
CONTAINER_NAME="maicro"
PORT="${MAICRO_PORT:-4321}"
HTTPS_PORT="${MAICRO_HTTPS_PORT:-443}"
DEFAULT_DATA_DIR="$HOME/maicro-data"
CONFIG_TEMPLATE_URL="${MAICRO_CONFIG_TEMPLATE_URL:-https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/config.platform.json}"
MAINTENANCE_URL="${MAICRO_MAINTENANCE_URL:-https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/docker-maintenance.sh}"

# Colors (using printf for POSIX compatibility)
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

printf "${CYAN}"
echo "               _    ___                 "
echo "   _ __ ___   / \  |_ _| ___  _ __  ___ "
echo "  | '_ \` _ \ / _ \  | | / __|| '__|/ _ \\"
echo "  | | | | | / ___ \ | || |__ | |  | (_) |"
echo "  |_| |_| |_/_/  \_\___|\___||_|   \___/"
echo ""
printf "${NC}"
echo ""
echo "  https://maicro.app | Learn more about mAIcro"
echo ""

# Parse arguments
DATA_DIR="${1:-$DEFAULT_DATA_DIR}"
APP_DATA_DIR=""
OS_NAME=$(uname -s)

# Wait for the Docker daemon to become available (up to ~3 minutes)
wait_for_docker() {
    for _ in $(seq 1 90); do
        if docker info > /dev/null 2>&1; then
            return 0
        fi
        sleep 2
    done
    return 1
}

# Install Docker if not present
if ! command -v docker > /dev/null 2>&1; then
    printf "${YELLOW}Docker is not installed. Installing it now...${NC}\n"
    echo ""

    if [ "$OS_NAME" = "Darwin" ]; then
        # macOS: install Docker Desktop via Homebrew
        if command -v brew > /dev/null 2>&1; then
            printf "${YELLOW}Installing Docker Desktop via Homebrew...${NC}\n"
            if ! brew install --cask docker; then
                printf "${RED}ERROR: Failed to install Docker Desktop via Homebrew.${NC}\n"
                echo ""
                echo "Install Docker Desktop manually from:"
                echo "  https://www.docker.com/products/docker-desktop"
                echo ""
                exit 1
            fi
        else
            printf "${RED}ERROR: Docker is not installed and Homebrew is not available to install it.${NC}\n"
            echo ""
            echo "Either install Homebrew first (https://brew.sh) and re-run this script,"
            echo "or install Docker Desktop manually from:"
            echo "  https://www.docker.com/products/docker-desktop"
            echo ""
            exit 1
        fi
    else
        # Linux / WSL: use Docker's official convenience script
        printf "${YELLOW}Installing Docker Engine (you may be asked for your password)...${NC}\n"
        if ! curl -fsSL https://get.docker.com | sh; then
            printf "${RED}ERROR: Automatic Docker installation failed.${NC}\n"
            echo ""
            echo "Install Docker manually, then re-run this script:"
            echo "  Linux:  https://docs.docker.com/engine/install/"
            echo "  WSL:    https://www.docker.com/products/docker-desktop"
            echo ""
            exit 1
        fi
        printf "${GREEN}OK: Docker installed${NC}\n"
    fi
fi

# Check Docker is running
if ! docker info > /dev/null 2>&1; then
    if [ "$OS_NAME" = "Darwin" ]; then
        printf "${YELLOW}Starting Docker Desktop...${NC}\n"
        open -a Docker 2>/dev/null || open -a "Docker Desktop" 2>/dev/null || true
        if ! wait_for_docker; then
            printf "${RED}ERROR: Docker Desktop did not start.${NC}\n"
            echo "Start Docker Desktop manually, then re-run this script."
            exit 1
        fi
    else
        echo ""
        printf "${YELLOW}  Docker needs a little setup before we can continue.${NC}\n"
        printf "${YELLOW}  You may be asked for your password.${NC}\n"
        echo ""

        # Start Docker service if possible
        if command -v systemctl > /dev/null 2>&1; then
            printf "  Starting Docker service...\n"
            sudo systemctl enable --now docker 2>/dev/null || sudo systemctl start docker 2>/dev/null || true
            sleep 1
        elif command -v service > /dev/null 2>&1; then
            printf "  Starting Docker service...\n"
            sudo service docker start 2>/dev/null || true
            sleep 1
        fi

        # Add user to docker group and apply immediately
        if ! docker info > /dev/null 2>&1; then
            printf "  Setting up Docker permissions for your user...\n"
            sudo usermod -aG docker "$USER"
            # Apply group change immediately via sg and re-run this script
            printf "${GREEN}  OK: Re-running setup with new permissions...${NC}\n"
            echo ""
            sg docker -c "sh $0 $*"
            exit $?
        fi
    fi
fi

printf "${GREEN}OK: Docker is running${NC}\n"

# Resolve to absolute path
DATA_DIR=$(cd "$(dirname "$DATA_DIR")" 2>/dev/null && pwd)/$(basename "$DATA_DIR") || DATA_DIR="$DEFAULT_DATA_DIR"
APP_DATA_DIR="${DATA_DIR}/data"

# Create data directory
printf "${YELLOW}Data directory: ${DATA_DIR}${NC}\n"
mkdir -p "$DATA_DIR"
mkdir -p "$APP_DATA_DIR"
mkdir -p "${DATA_DIR}/config"

if ! curl -fsSL "$MAINTENANCE_URL" -o "${DATA_DIR}/docker-maintenance.sh.tmp"; then
    rm -f "${DATA_DIR}/docker-maintenance.sh.tmp"
    printf "${RED}ERROR: Failed to download Docker maintenance script from:${NC} %s\n" "$MAINTENANCE_URL"
    exit 1
fi
mv "${DATA_DIR}/docker-maintenance.sh.tmp" "${DATA_DIR}/docker-maintenance.sh"
. "${DATA_DIR}/docker-maintenance.sh"
check_storage
offer_image_cleanup

# Create platform config file from the published template (only if it doesn't already exist)
CONFIG_FILE="${DATA_DIR}/config/config.platform.json"
if [ -f "$CONFIG_FILE" ]; then
    printf "${GREEN}OK: Platform config already exists, skipping download${NC}\n"
else
    printf "${YELLOW}Downloading platform config template...${NC}\n"
    if ! curl -fsSL "$CONFIG_TEMPLATE_URL" -o "$CONFIG_FILE"; then
        printf "${RED}ERROR: Failed to download config template from:${NC} %s\n" "$CONFIG_TEMPLATE_URL"
        exit 1
    fi
fi

# Create update script
cat > "${DATA_DIR}/update.sh" << 'EOF'
#!/bin/sh
# mAIcro Update Script - Pull latest image and restart container

set -e

IMAGE="bloxez/maicro-g2a:latest"
CONTAINER_NAME="maicro"
DATA_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DATA_DIR="${DATA_DIR}/data"
CONFIG_PATH="${DATA_DIR}/config/config.platform.json"
CONFIG_TEMPLATE_URL="${MAICRO_CONFIG_TEMPLATE_URL:-https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/config.platform.json}"
MAINTENANCE_URL="${MAICRO_MAINTENANCE_URL:-https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/docker-maintenance.sh}"

# Parse flags before checking for old images.
FORCE_CONFIG=0
CLEANUP_ANSWER=""
for arg in "$@"; do
    case "$arg" in
        -f|--force) FORCE_CONFIG=1 ;;
        -y|--yes) CLEANUP_ANSWER=yes ;;
    esac
done

if [ ! -f "${DATA_DIR}/docker-maintenance.sh" ]; then
    if ! curl -fsSL "$MAINTENANCE_URL" -o "${DATA_DIR}/docker-maintenance.sh.tmp"; then
        rm -f "${DATA_DIR}/docker-maintenance.sh.tmp"
        echo "ERROR: Failed to download Docker maintenance script from ${MAINTENANCE_URL}" >&2
        exit 1
    fi
    mv "${DATA_DIR}/docker-maintenance.sh.tmp" "${DATA_DIR}/docker-maintenance.sh"
fi
. "${DATA_DIR}/docker-maintenance.sh"
check_storage
offer_image_cleanup "$CLEANUP_ANSWER"

echo "Checking for updates..."

# Download config template only if it doesn't exist, or -f flag is set
CONFIG_CHANGED=0
if [ "$FORCE_CONFIG" -eq 1 ]; then
    echo "Force-updating platform config template..."
    if ! curl -fsSL "$CONFIG_TEMPLATE_URL" -o "$CONFIG_PATH"; then
        echo "ERROR: Failed to download config template from ${CONFIG_TEMPLATE_URL}"
        exit 1
    fi
    CONFIG_CHANGED=1
elif [ ! -f "$CONFIG_PATH" ]; then
    echo "Downloading platform config template (first time)..."
    mkdir -p "$(dirname "$CONFIG_PATH")"
    if ! curl -fsSL "$CONFIG_TEMPLATE_URL" -o "$CONFIG_PATH"; then
        echo "ERROR: Failed to download config template from ${CONFIG_TEMPLATE_URL}"
        exit 1
    fi
    CONFIG_CHANGED=1
else
    echo "OK: Platform config exists, preserving local customisations (use -f to overwrite)"
fi

# Get current image digest
CURRENT_DIGEST=$(docker inspect --format='{{.Image}}' "$CONTAINER_NAME" 2>/dev/null || echo "")
CURRENT_IMAGE=$(docker inspect --format='{{.Config.Image}}' "$CONTAINER_NAME" 2>/dev/null || echo "")

# Pull latest
echo "Pulling latest image..."
docker pull "$IMAGE"

# Get new image digest
if ! NEW_DIGEST=$(docker inspect --format='{{.Id}}' "$IMAGE") || [ -z "$NEW_DIGEST" ]; then
    echo "ERROR: Could not inspect the pulled mAIcro image." >&2
    exit 1
fi
check_storage
save_previous_image "$CURRENT_DIGEST" "$NEW_DIGEST" "$CURRENT_IMAGE"

ENV_CHANGED=0
if [ -n "$CURRENT_DIGEST" ]; then
    if ! CONTAINER_ENV=$(docker inspect --format='{{range .Config.Env}}{{println .}}{{end}}' "$CONTAINER_NAME"); then
        echo "ERROR: Could not read the existing container environment." >&2
        exit 1
    fi
    EXISTING_OPENROUTER_KEY=$(printf '%s\n' "$CONTAINER_ENV" | sed -n 's/^OPENROUTER_API_KEY=//p')
    unset CONTAINER_ENV
    if [ "${OPENROUTER_API_KEY+x}" = x ]; then
        [ "$OPENROUTER_API_KEY" = "$EXISTING_OPENROUTER_KEY" ] || ENV_CHANGED=1
    else
        OPENROUTER_API_KEY=$EXISTING_OPENROUTER_KEY
    fi
    unset EXISTING_OPENROUTER_KEY
fi
export OPENROUTER_API_KEY

if [ "$CURRENT_DIGEST" = "$NEW_DIGEST" ]; then
        if [ "$CONFIG_CHANGED" -eq 1 ] || [ "$ENV_CHANGED" -eq 1 ]; then
            echo "OK: Image unchanged, but configuration changed. Restarting container..."
        else
    echo "OK: Already on latest version"
    exit 0
        fi
fi

echo "New version available, updating..."

# Stop and remove old container
docker stop "$CONTAINER_NAME" 2>/dev/null || true
docker rm "$CONTAINER_NAME" 2>/dev/null || true

# Get port from environment or default
PORT="${MAICRO_PORT:-4321}"
HTTPS_PORT="${MAICRO_HTTPS_PORT:-443}"

# Restart with same settings
echo "Starting updated container..."
docker run -d \
    --name "$CONTAINER_NAME" \
    -p "${PORT}:3456" \
    -p "${HTTPS_PORT}:443" \
    -v "${DATA_DIR}:/app/runtime/userdata" \
    -v "${APP_DATA_DIR}:/app/data" \
    -e "CONFIG_PATH=/app/runtime/userdata/config/config.platform.json" \
    -e "HOST_UID=$(id -u)" \
    -e "HOST_GID=$(id -g)" \
    -e OPENROUTER_API_KEY \
    -e "MAICRO_UNI_SECRET=${MAICRO_UNI_SECRET:-maicro-first-boot}" \
    -e "JWT_SECRET_INTERNAL_SIGNING_KEY=${JWT_SECRET_INTERNAL_SIGNING_KEY:-${MAICRO_UNI_SECRET:-maicro-first-boot}}" \
    -e "POSTGRES_PASSWORD=${POSTGRES_PASSWORD:-maicro-first-boot}" \
    -e "MAICRO_ADMIN_KEY=${MAICRO_ADMIN_KEY:-maicrog2a}" \
    -e MAICRO_MCP_KEY -e DEMO_NAME -e DEMO_EMAIL -e DEMO_PASSWORD \
    -e AGENT_NAME -e AGENT_EMAIL -e AGENT_PASSWORD \
    -e "ROOT_INSTANCE=${ROOT_INSTANCE:-root}" \
    -e "ROOT_KEY=${ROOT_KEY:-rootg2a}" \
    --add-host=host.docker.internal:host-gateway \
    --restart unless-stopped \
    "$IMAGE"

READY=0
for _ in $(seq 1 300); do
    if docker exec "$CONTAINER_NAME" test -f /app/data/canvas/ready 2>/dev/null \
        && curl -fsS "http://localhost:${PORT}/health" > /dev/null 2>&1; then
        READY=1
        break
    fi
    sleep 1
done

if [ "$READY" -eq 1 ]; then
    echo "OK: Update complete!"
    echo "mAIcro: http://localhost:${PORT}/ide"
    echo "Canvas: http://localhost:${PORT}/canvas"
    echo "Canvas credentials: docker exec ${CONTAINER_NAME} canvas-credentials"
    echo "mAIcro HTTPS: https://localhost:${HTTPS_PORT}/ide"
    offer_image_cleanup "$CLEANUP_ANSWER"
    check_storage
else
    echo "ERROR: Failed to start updated container"
    docker logs "$CONTAINER_NAME"
    exit 1
fi
EOF

chmod +x "${DATA_DIR}/update.sh"

# Create/refresh remove script from published template (single source of truth)
REMOVE_SCRIPT_URL="${MAICRO_REMOVE_SCRIPT_URL:-https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/remove.sh}"
if ! curl -fsSL "$REMOVE_SCRIPT_URL" -o "${DATA_DIR}/remove.sh"; then
    printf "${RED}ERROR: Failed to download remove script from:${NC} %s\n" "$REMOVE_SCRIPT_URL"
    exit 1
fi
chmod +x "${DATA_DIR}/remove.sh"

# Pull latest image
CURRENT_DIGEST=$(docker inspect --format='{{.Image}}' "$CONTAINER_NAME" 2>/dev/null || echo "")
CURRENT_IMAGE=$(docker inspect --format='{{.Config.Image}}' "$CONTAINER_NAME" 2>/dev/null || echo "")
printf "${YELLOW}Pulling mAIcro image...${NC}\n"
docker pull "$IMAGE"
NEW_DIGEST=$(docker inspect --format='{{.Id}}' "$IMAGE")
check_storage
save_previous_image "$CURRENT_DIGEST" "$NEW_DIGEST" "$CURRENT_IMAGE"

EXISTING_CONTAINER=$(docker ps -aq -f name="$CONTAINER_NAME")
if [ "${OPENROUTER_API_KEY+x}" != x ] && [ -n "$EXISTING_CONTAINER" ]; then
    if ! CONTAINER_ENV=$(docker inspect --format='{{range .Config.Env}}{{println .}}{{end}}' "$CONTAINER_NAME"); then
        printf "${RED}ERROR: Could not read the existing container environment.${NC}\n" >&2
        exit 1
    fi
    OPENROUTER_API_KEY=$(printf '%s\n' "$CONTAINER_ENV" | sed -n 's/^OPENROUTER_API_KEY=//p')
    unset CONTAINER_ENV
fi

CREATE_MV="n"
if ( : < /dev/tty ) 2>/dev/null; then
    printf "Would you like to create a maicroverse instance now? [Y/n]: " > /dev/tty
    read -r CREATE_MV < /dev/tty || CREATE_MV="n"
    case "$CREATE_MV" in
        ""|y|Y|yes|YES)
            if [ -z "${OPENROUTER_API_KEY:-}" ]; then
                if ! stty -echo < /dev/tty; then
                    printf "${RED}ERROR: Could not hide terminal input for OPENROUTER_API_KEY${NC}\n" > /dev/tty
                    exit 1
                fi
                trap 'stty echo < /dev/tty' 0 1 2 3 15
                printf "Enter OPENROUTER_API_KEY (optional, input hidden): " > /dev/tty
                read -r OPENROUTER_API_KEY < /dev/tty
                stty echo < /dev/tty
                trap - 0 1 2 3 15
                printf "\n" > /dev/tty
                if [ -n "$OPENROUTER_API_KEY" ]; then
                    printf "OPENROUTER_API_KEY received (not validated).\n" > /dev/tty
                else
                    printf "No OPENROUTER_API_KEY entered; continuing without it.\n" > /dev/tty
                fi
            fi
            ;;
    esac
else
    echo "No interactive terminal detected; skipping maicroverse setup."
fi
export OPENROUTER_API_KEY

# Stop and remove existing container if it exists
if [ -n "$EXISTING_CONTAINER" ]; then
    printf "${YELLOW}Stopping existing mAIcro container...${NC}\n"
    docker stop "$CONTAINER_NAME" > /dev/null 2>&1 || true
    docker rm "$CONTAINER_NAME" > /dev/null 2>&1 || true
fi

# Run container
printf "${YELLOW}Starting mAIcro...${NC}\n"
docker run -d \
    --name "$CONTAINER_NAME" \
    -p "${PORT}:3456" \
    -p "${HTTPS_PORT}:443" \
    -v "${DATA_DIR}:/app/runtime/userdata" \
    -v "${APP_DATA_DIR}:/app/data" \
    -e "CONFIG_PATH=/app/runtime/userdata/config/config.platform.json" \
    -e "HOST_UID=$(id -u)" \
    -e "HOST_GID=$(id -g)" \
    -e OPENROUTER_API_KEY \
    -e "MAICRO_UNI_SECRET=${MAICRO_UNI_SECRET:-maicro-first-boot}" \
    -e "JWT_SECRET_INTERNAL_SIGNING_KEY=${JWT_SECRET_INTERNAL_SIGNING_KEY:-${MAICRO_UNI_SECRET:-maicro-first-boot}}" \
    -e "POSTGRES_PASSWORD=${POSTGRES_PASSWORD:-maicro-first-boot}" \
    -e "MAICRO_ADMIN_KEY=${MAICRO_ADMIN_KEY:-maicrog2a}" \
    -e MAICRO_MCP_KEY -e DEMO_NAME -e DEMO_EMAIL -e DEMO_PASSWORD \
    -e AGENT_NAME -e AGENT_EMAIL -e AGENT_PASSWORD \
    -e "ROOT_INSTANCE=${ROOT_INSTANCE:-root}" \
    -e "ROOT_KEY=${ROOT_KEY:-rootg2a}" \
    --add-host=host.docker.internal:host-gateway \
    --restart unless-stopped \
    "$IMAGE" > /dev/null

# Wait for the application to become ready
printf "${YELLOW}Waiting for mAIcro to start...${NC}\n"
READY=0
for _ in $(seq 1 300); do
    if docker exec "$CONTAINER_NAME" test -f /app/data/canvas/ready 2>/dev/null \
        && curl -fsS "http://localhost:${PORT}/health" > /dev/null 2>&1; then
        READY=1
        break
    fi
    sleep 1
done

# Check if mAIcro is ready
if [ "$READY" -eq 1 ]; then
    offer_image_cleanup
    check_storage
    echo ""
    printf "${GREEN}OK: mAIcro is running!${NC}\n"
    echo ""
    echo "  HTTP:"
    printf "    IDE:      ${CYAN}http://localhost:${PORT}/ide${NC}\n"
    printf "    Canvas:   ${CYAN}http://localhost:${PORT}/canvas${NC}\n"
    printf "    GraphQL:  ${CYAN}http://localhost:${PORT}/graphql${NC}\n"
    echo ""
    echo "  HTTPS:"
    printf "    IDE:      ${CYAN}https://localhost:${HTTPS_PORT}/ide${NC}\n"
    printf "    GraphQL:  ${CYAN}https://localhost:${HTTPS_PORT}/graphql${NC}\n"
    echo ""
    echo "  Data:     ${DATA_DIR}"
    echo "  DB Data:  ${APP_DATA_DIR}"
    echo ""
    echo "Commands:"
    printf "  Accounts: ${YELLOW}docker exec %s canvas-credentials${NC}\n" "$CONTAINER_NAME"
    printf "  Update:  ${YELLOW}${DATA_DIR}/update.sh${NC}\n"
    printf "  Remove:  ${YELLOW}${DATA_DIR}/remove.sh${NC}\n"
    printf "  Stop:    ${YELLOW}docker stop maicro${NC}\n"
    printf "  Start:   ${YELLOW}docker start maicro${NC}\n"
    printf "  Logs:    ${YELLOW}docker logs -f maicro${NC}\n"
    printf "  Force Remove: ${YELLOW}docker rm -f maicro${NC}\n"
    echo ""

    case "$CREATE_MV" in
        ""|y|Y|yes|YES)
            docker exec -i "$CONTAINER_NAME" bash -lc 'curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/create-mv.sh -o /tmp/create-mv.sh && bash /tmp/create-mv.sh'
            ;;
        *)
            echo "Skipped. You can create one later with:"
            printf "  ${YELLOW}docker exec -it maicro bash -lc 'curl -fsSL https://raw.githubusercontent.com/bloxez/maicroverse/main/create-mv.sh | bash'${NC}\n"
            ;;
    esac
else
    printf "${RED}ERROR: mAIcro did not become ready${NC}\n"
    echo "Check logs with: docker logs $CONTAINER_NAME"
    exit 1
fi
