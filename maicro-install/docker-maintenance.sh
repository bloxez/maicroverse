#!/bin/sh

# Shared by the installer and the generated update script.
BACKUP_REPOSITORY="bloxez/maicro-g2a"

check_disk_space() {
    disk_path=$1
    disk_label=$2
    if ! disk_report=$(df -Pk "$disk_path"); then
        echo "WARNING: Could not check disk space for $disk_label ($disk_path)." >&2
        return
    fi
    disk_usage=$(printf '%s\n' "$disk_report" | awk 'NR > 1 {gsub(/%/, "", $5); print $5; exit}')
    case "$disk_usage" in
        ''|*[!0-9]*)
            echo "WARNING: Could not determine disk usage for $disk_label ($disk_path)." >&2
            return
            ;;
    esac
    if [ "$disk_usage" -ge 80 ]; then
        printf '\n*** WARNING: %s disk is %s%% full (%s). Free space before continuing. ***\n\n' \
            "$disk_label" "$disk_usage" "$disk_path" >&2
    fi
}

check_storage() {
    check_disk_space "$DATA_DIR" "mAIcro data"
    if ! docker_root=$(docker info --format '{{.DockerRootDir}}'); then
        echo "WARNING: Could not determine Docker's storage location." >&2
    elif [ -d "$docker_root" ]; then
        check_disk_space "$docker_root" "Docker"
    else
        echo "WARNING: Docker storage is not accessible on this host; check Docker Desktop or the remote Docker host separately." >&2
    fi
}

save_previous_image() {
    previous_id=$1
    new_id=$2
    previous_name=$3
    if [ -z "$previous_id" ] || [ "$previous_id" = "$new_id" ]; then
        return
    fi
    if [ "$previous_name" != "$IMAGE" ]; then
        if [ "$previous_name" != "$previous_id" ] ||
            [ "$(docker inspect --format='{{index .Config.Labels "org.maicro.managed-image"}}' "$CONTAINER_NAME")" != "$IMAGE" ]; then
            echo "WARNING: Existing container does not use $IMAGE; its image will not be managed." >&2
            return
        fi
    fi
    short_id=$(printf '%s' "$previous_id" | sed 's/^sha256://' | cut -c1-12)
    backup_tag="${BACKUP_REPOSITORY}:maicro-backup-$(date -u +%Y%m%d%H%M%S)-${short_id}"
    echo "Keeping previous mAIcro image as $backup_tag"
    docker image tag "$previous_id" "$backup_tag"
}

offer_image_cleanup() {
    if ! backup_tags=$(docker image ls --format '{{.Repository}}:{{.Tag}} {{.ID}}' \
        --filter "reference=${BACKUP_REPOSITORY}:maicro-backup-*"); then
        echo "WARNING: Could not list previous mAIcro images." >&2
        return 1
    fi
    old_tags=$(printf '%s\n' "$backup_tags" | sort -r |
        awk 'NF == 2 { if (seen[$2]++) print $1; else if (++count > 2) print $1 }')
    [ -n "$old_tags" ] || return 0

    echo "Older mAIcro image backups are available for removal; the two newest backups will be kept."
    if [ "${1:-}" = "yes" ]; then
        cleanup_answer=yes
    else
        if [ ! -t 1 ] || [ ! -r /dev/tty ]; then
            echo "No interactive terminal; keeping all image backups."
            return 0
        fi
        printf 'Remove older mAIcro image versions? [Y/n]: ' > /dev/tty
        if ! read -r cleanup_answer < /dev/tty; then
            echo "WARNING: Could not read confirmation; keeping image backups." >&2
            return 0
        fi
    fi
    case "$cleanup_answer" in
        ""|y|Y|yes|YES)
            printf '%s\n' "$old_tags" | while IFS= read -r old_tag; do
                [ -n "$old_tag" ] || continue
                docker image rm "$old_tag" || exit 1
            done
            ;;
        *) echo "Keeping all image backups." ;;
    esac
}
