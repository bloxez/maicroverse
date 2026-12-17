#!/bin/sh
# mAIcro Remove Script - Remove container and optionally remove persisted data

set -e

CONTAINER_NAME="maicro"
DATA_DIR="$(cd "$(dirname "$0")" && pwd)"
FORCE=0

if [ "${1:-}" = "-f" ] || [ "${1:-}" = "--force" ]; then
    FORCE=1
fi

echo "WARNING: This will remove the mAIcro container: ${CONTAINER_NAME}"
if [ "$FORCE" -eq 1 ]; then
    CONFIRM_CONTAINER="y"
else
    printf "Remove container now? [y/N]: "
    read -r CONFIRM_CONTAINER
fi

case "$CONFIRM_CONTAINER" in
    y|Y|yes|YES)
        echo "Stopping and removing container..."
        docker stop "$CONTAINER_NAME" 2>/dev/null || true
        docker rm "$CONTAINER_NAME" 2>/dev/null || true
        ;;
    *)
        echo "Cancelled."
        exit 0
        ;;
esac

echo "OK: Container removed (or was not present)."
echo ""
echo "Persisted data directory: ${DATA_DIR}"
if [ "$FORCE" -eq 1 ]; then
    CONFIRM_DATA="y"
else
    printf "Also remove persisted data from host? [y/N]: "
    read -r CONFIRM_DATA
fi

case "$CONFIRM_DATA" in
    y|Y|yes|YES)
        case "$DATA_DIR" in
            /|"$HOME"|/home|/Users)
                echo "ERROR: Refusing to remove unsafe directory: ${DATA_DIR}" >&2
                exit 1
                ;;
            /home/*/*|/Users/*/*) ;;
            /home/*|/Users/*)
                echo "ERROR: Refusing to remove a home directory: ${DATA_DIR}" >&2
                exit 1
                ;;
        esac
        if [ ! -f "$DATA_DIR/update.sh" ]; then
            echo "ERROR: Refusing to remove ${DATA_DIR}: update.sh is missing." >&2
            exit 1
        fi
        echo "Removing persisted data and maintenance scripts..."
        find "$DATA_DIR" -xdev -depth -mindepth 1 -delete
        rmdir "$DATA_DIR"
        echo "OK: Persisted data directory removed."
        ;;
    *)
        echo "Data kept at: ${DATA_DIR}"
        ;;
esac
