#!/bin/sh

set -e

IMAGE="bloxez/maicro-g2a:latest"
CONTAINER_NAME="maicro"
DATA_DIR="${MAICRO_UPDATE_DATA_DIR:?Update data directory is required}"
APP_DATA_DIR="${DATA_DIR}/data"
CONFIG_PATH="${DATA_DIR}/config/config.platform.json"
CONFIG_TEMPLATE_URL="${MAICRO_CONFIG_TEMPLATE_URL:-https://raw.githubusercontent.com/bloxez/maicroverse/main/maicro-install/config.platform.json}"

FORCE_CONFIG=0
CLEANUP_ANSWER=""
for arg in "$@"; do
    case "$arg" in
        -f|--force) FORCE_CONFIG=1 ;;
        -y|--yes) CLEANUP_ANSWER=yes ;;
    esac
done

. "${MAICRO_UPDATE_MAINTENANCE:?Update maintenance script is required}"
check_storage
offer_image_cleanup "$CLEANUP_ANSWER"

echo "Checking for updates..."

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

CURRENT_DIGEST=$(docker inspect --format='{{.Image}}' "$CONTAINER_NAME" 2>/dev/null || echo "")
CURRENT_IMAGE=$(docker inspect --format='{{.Config.Image}}' "$CONTAINER_NAME" 2>/dev/null || echo "")

echo "Pulling latest image..."
docker pull "$IMAGE"

if ! NEW_DIGEST=$(docker inspect --format='{{.Id}}' "$IMAGE") || [ -z "$NEW_DIGEST" ]; then
    echo "ERROR: Could not inspect the pulled mAIcro image." >&2
    exit 1
fi
echo "Checking the migration pack in the target image..."
if ! docker run --rm --network none --entrypoint deno "$NEW_DIGEST" \
    run --allow-read=/app/migrations /app/migrate.ts --check /app/migrations; then
    echo "ERROR: The target image's migration pack could not be validated; the existing container was not stopped." >&2
    exit 1
fi
check_storage
save_previous_image "$CURRENT_DIGEST" "$NEW_DIGEST" "$CURRENT_IMAGE"

run_migrations() {
    if ! docker exec "$CONTAINER_NAME" maicro-migrate; then
        echo "ERROR: Instance migrations failed. Fix the reported errors and retry the update." >&2
        return 1
    fi
}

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
        run_migrations
        echo "OK: Already on latest version"
        exit 0
    fi
fi

echo "New version available, updating..."

docker stop "$CONTAINER_NAME" 2>/dev/null || true
docker rm "$CONTAINER_NAME" 2>/dev/null || true

PORT="${MAICRO_PORT:-4321}"
HTTPS_PORT="${MAICRO_HTTPS_PORT:-443}"

echo "Starting updated container..."
docker run -d \
    --name "$CONTAINER_NAME" \
    --label "org.maicro.managed-image=$IMAGE" \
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
    "$NEW_DIGEST"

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
    run_migrations
    echo "OK: Update complete!"
    echo "mAIcro: http://localhost:${PORT}/ide"
    echo "Canvas: http://localhost:${PORT}/canvas"
    echo "Canvas credentials: docker exec ${CONTAINER_NAME} canvas-credentials"
    HTTPS_DISPLAY_PORT=""
    [ "$HTTPS_PORT" = 443 ] || HTTPS_DISPLAY_PORT=":${HTTPS_PORT}"
    echo "mAIcro HTTPS: https://localhost${HTTPS_DISPLAY_PORT}/ide"
    offer_image_cleanup "$CLEANUP_ANSWER"
    check_storage
else
    echo "ERROR: Failed to start updated container"
    docker logs "$CONTAINER_NAME"
    exit 1
fi
