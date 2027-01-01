#!/bin/sh
set -eu

TEST_DIR=$(mktemp -d)
trap 'rm -f "$TEST_DIR/docker" "$TEST_DIR/df" "$TEST_DIR/curl" "$TEST_DIR/sleep" "$TEST_DIR/actions" "$TEST_DIR/downloads" "$TEST_DIR/output" "$TEST_DIR/key" "$TEST_DIR/update.sh" "$TEST_DIR/docker-maintenance.sh" "$TEST_DIR/remote-updater.sh" "$TEST_DIR/remote-maintenance.sh" "$TEST_DIR/config/config.platform.json" "$TEST_DIR/removal/remove.sh" "$TEST_DIR/removal/update.sh" "$TEST_DIR/removal/data/.test" "$TEST_DIR/unrecognized/remove.sh" "$TEST_DIR/unrecognized/data/.test"; rmdir "$TEST_DIR/removal/data" "$TEST_DIR/removal" "$TEST_DIR/unrecognized/data" "$TEST_DIR/unrecognized" "$TEST_DIR/config" "$TEST_DIR/data" "$TEST_DIR" 2>/dev/null || true' EXIT
INSTALLER_DIR="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
MAINTENANCE="$INSTALLER_DIR/docker-maintenance.sh"
export TEST_DIR MAINTENANCE
PATH="$TEST_DIR:$PATH"
export PATH

cat > "$TEST_DIR/docker" <<'EOF'
#!/bin/sh
case "$1 $2" in
    "image ls")
        case "$*" in *"reference=bloxez/maicro-g2a:maicro-backup-*"*) ;; *) exit 1 ;; esac
        printf '%s\n' \
            'bloxez/maicro-g2a:maicro-backup-20260104000000-dddd dddd' \
            'bloxez/maicro-g2a:maicro-backup-20260103000000-cccc cccc' \
            'bloxez/maicro-g2a:maicro-backup-20260102000000-cccc cccc' \
            'bloxez/maicro-g2a:maicro-backup-20260101000000-bbbb bbbb'
        ;;
    "image rm"|"image tag") printf '%s\n' "$*" >> "$TEST_DIR/actions" ;;
    "info --format") printf '%s\n' "$TEST_DIR" ;;
    "inspect --format={{.Image}}") printf '%s\n' 'sha256:aaaaaaaaaaaa0000' ;;
    "inspect --format={{.Config.Image}}") printf '%s\n' 'bloxez/maicro-g2a:latest' ;;
    'inspect --format={{index .Config.Labels "org.maicro.managed-image"}}') printf '%s\n' 'bloxez/maicro-g2a:latest' ;;
    "inspect --format={{.Id}}") printf '%s\n' "${TEST_NEW_DIGEST:-sha256:bbbbbbbbbbbb0000}" ;;
    "inspect --format={{range .Config.Env}}{{println .}}{{end}}") printf 'OPENROUTER_API_KEY=%s\n' "${TEST_OLD_KEY:-synthetic-existing}" ;;
    pull*) printf '%s\n' "$*" >> "$TEST_DIR/actions" ;;
    stop*|rm*) printf '%s\n' "$*" >> "$TEST_DIR/actions" ;;
    "run --rm")
        printf '%s\n' "$*" >> "$TEST_DIR/actions"
        [ "${TEST_PACK_FAIL:-0}" != 1 ]
        ;;
    "run -d")
        printf '%s\n' "$*" >> "$TEST_DIR/actions"
        printf '%s' "${OPENROUTER_API_KEY:-}" > "$TEST_DIR/key"
        ;;
    "ps -q") printf '%s\n' 'container-id' ;;
    "exec maicro")
        if [ "$*" = "exec maicro maicro-migrate" ]; then
            printf '%s\n' "$*" >> "$TEST_DIR/actions"
            [ "${TEST_MIGRATION_FAIL:-0}" != 1 ]
        else
            [ "$*" = "exec maicro test -f /app/data/canvas/ready" ]
        fi
        ;;
    *) exit 1 ;;
esac
EOF
cat > "$TEST_DIR/df" <<'EOF'
#!/bin/sh
printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
printf 'test 100 80 20 %s%% /\n' "$TEST_USAGE"
EOF
chmod +x "$TEST_DIR/docker" "$TEST_DIR/df"
cat > "$TEST_DIR/curl" <<'EOF'
#!/bin/sh
if [ "$1" = "-fsSL" ] && [ "${3:-}" = "-o" ]; then
    case "$2" in
        */update-impl.sh) name=updater; source="$TEST_DIR/remote-updater.sh" ;;
        */docker-maintenance.sh) name=maintenance; source="$TEST_DIR/remote-maintenance.sh" ;;
        */config.platform.json) printf '{}\n' > "$4"; exit 0 ;;
        *) exit 1 ;;
    esac
    printf '%s\n' "$name" >> "$TEST_DIR/downloads"
    if [ "${TEST_FETCH_FAIL:-}" = "$name" ]; then
        printf 'partial download' > "$4"
        exit 1
    fi
    if [ "${TEST_INVALID_SCRIPT:-}" = "$name" ]; then
        printf '#!/bin/sh\nif\n' > "$4"
    else
        cp "$source" "$4"
    fi
else
    [ "$*" = "-fsS http://localhost:4321/health" ]
fi
EOF
chmod +x "$TEST_DIR/curl"

export TEST_USAGE=79
sh -c '. "$MAINTENANCE"; check_disk_space "$TEST_DIR" test' 2> "$TEST_DIR/output"
test ! -s "$TEST_DIR/output"
export TEST_USAGE=80
sh -c '. "$MAINTENANCE"; check_disk_space "$TEST_DIR" test' 2> "$TEST_DIR/output"
grep -q '80% full' "$TEST_DIR/output"

sh -c '. "$MAINTENANCE"; offer_image_cleanup' </dev/null > "$TEST_DIR/output"
test ! -e "$TEST_DIR/actions"
grep -q 'keeping all image backups' "$TEST_DIR/output"

printf 'n\n' | script -q -e -c 'sh -c '"'"'. "$MAINTENANCE"; offer_image_cleanup'"'"'' /dev/null > "$TEST_DIR/output"
test ! -e "$TEST_DIR/actions"

printf '\n' | script -q -e -c 'sh -c '"'"'. "$MAINTENANCE"; offer_image_cleanup'"'"'' /dev/null > "$TEST_DIR/output"
test "$(wc -l < "$TEST_DIR/actions")" -eq 2
grep -q 'image rm bloxez/maicro-g2a:maicro-backup-20260102000000-cccc' "$TEST_DIR/actions"
grep -q 'image rm bloxez/maicro-g2a:maicro-backup-20260101000000-bbbb' "$TEST_DIR/actions"

rm "$TEST_DIR/actions"
IMAGE=bloxez/maicro-g2a:latest
CONTAINER_NAME=maicro
export IMAGE CONTAINER_NAME
sh -c '. "$MAINTENANCE"; save_previous_image sha256:aaaaaaaaaaaa0000 sha256:bbbbbbbbbbbb0000 "$IMAGE"'
grep -q 'image tag sha256:aaaaaaaaaaaa0000 bloxez/maicro-g2a:maicro-backup-' "$TEST_DIR/actions"
rm "$TEST_DIR/actions"
sh -c '. "$MAINTENANCE"; save_previous_image sha256:aaaaaaaaaaaa0000 sha256:aaaaaaaaaaaa0000 "$IMAGE"'
test ! -e "$TEST_DIR/actions"
sh -c '. "$MAINTENANCE"; save_previous_image sha256:aaaaaaaaaaaa0000 sha256:bbbbbbbbbbbb0000 unrelated:latest' 2> "$TEST_DIR/output"
test ! -e "$TEST_DIR/actions"
grep -q 'will not be managed' "$TEST_DIR/output"
sh -c '. "$MAINTENANCE"; save_previous_image sha256:aaaaaaaaaaaa0000 sha256:bbbbbbbbbbbb0000 sha256:aaaaaaaaaaaa0000'
grep -q 'image tag sha256:aaaaaaaaaaaa0000' "$TEST_DIR/actions"
rm "$TEST_DIR/actions"

mkdir "$TEST_DIR/config" "$TEST_DIR/data"
touch "$TEST_DIR/config/config.platform.json"
cp "$MAINTENANCE" "$TEST_DIR/docker-maintenance.sh"
cp "$MAINTENANCE" "$TEST_DIR/remote-maintenance.sh"
cp "$INSTALLER_DIR/update-impl.sh" "$TEST_DIR/remote-updater.sh"
TMPDIR="$TEST_DIR"
export TMPDIR
printf '#!/bin/sh\nexit 0\n' > "$TEST_DIR/sleep"
chmod +x "$TEST_DIR/sleep"
sed -n '/^cat > "\${DATA_DIR}\/update.sh" << .EOF./,/^EOF$/p' "$INSTALLER_DIR/run.sh" |
    sed '1d;$d' > "$TEST_DIR/update.sh"
(unset OPENROUTER_API_KEY; sh "$TEST_DIR/update.sh") </dev/null > "$TEST_DIR/output" 2>&1
grep -q 'OK: Update complete!' "$TEST_DIR/output"
grep -Fq 'mAIcro HTTPS: https://localhost/ide' "$TEST_DIR/output"
grep -Fq -- '-p 443:443' "$TEST_DIR/actions"
grep -q 'Canvas credentials: docker exec maicro canvas-credentials' "$TEST_DIR/output"
grep -q '80% full' "$TEST_DIR/output"
grep -q 'image tag sha256:aaaaaaaaaaaa0000' "$TEST_DIR/actions"
grep -q '^run -d' "$TEST_DIR/actions"
grep -q '^exec maicro maicro-migrate' "$TEST_DIR/actions"
test "$(cat "$TEST_DIR/key")" = "synthetic-existing"
if grep -q 'synthetic-existing' "$TEST_DIR/actions" "$TEST_DIR/output"; then
    echo "Updater exposed the API key in arguments or output." >&2
    exit 1
fi
if grep -q '^image rm' "$TEST_DIR/actions"; then
    echo "Non-interactive updater removed an image." >&2
    exit 1
fi

rm "$TEST_DIR/actions"
printf '\necho "Refreshed updater ran"\n' >> "$TEST_DIR/remote-updater.sh"
printf '\necho "Refreshed maintenance loaded"\n' >> "$TEST_DIR/remote-maintenance.sh"
(unset OPENROUTER_API_KEY; MAICRO_HTTPS_PORT=8443 sh "$TEST_DIR/update.sh" -y) </dev/null > "$TEST_DIR/output" 2>&1
grep -q 'Refreshed updater ran' "$TEST_DIR/output"
grep -q 'Refreshed maintenance loaded' "$TEST_DIR/output"
grep -Fq 'mAIcro HTTPS: https://localhost:8443/ide' "$TEST_DIR/output"
grep -Fq -- '-p 8443:443' "$TEST_DIR/actions"
test "$(grep -c '^updater$' "$TEST_DIR/downloads")" -eq 2
test "$(grep -c '^maintenance$' "$TEST_DIR/downloads")" -eq 2
test "$(grep -c '^image rm' "$TEST_DIR/actions")" -eq 4
if grep '^image rm' "$TEST_DIR/actions" | grep -vE 'maicro-backup-2026010(1|2)000000-'; then
    echo "Updater removed an image outside the eligible backups." >&2
    exit 1
fi

rm "$TEST_DIR/actions"
(unset OPENROUTER_API_KEY; sh "$TEST_DIR/update.sh" -f -y) </dev/null > "$TEST_DIR/output" 2>&1
grep -q 'Force-updating platform config template' "$TEST_DIR/output"
test "$(grep -c '^image rm' "$TEST_DIR/actions")" -eq 4

rm "$TEST_DIR/actions"
TEST_NEW_DIGEST=sha256:aaaaaaaaaaaa0000 OPENROUTER_API_KEY=synthetic-replacement \
    sh "$TEST_DIR/update.sh" </dev/null > "$TEST_DIR/output" 2>&1
grep -q '^run -d' "$TEST_DIR/actions"
test "$(cat "$TEST_DIR/key")" = "synthetic-replacement"
if grep -q 'synthetic-replacement' "$TEST_DIR/actions" "$TEST_DIR/output"; then
    echo "Updater exposed the replacement API key in arguments or output." >&2
    exit 1
fi

rm "$TEST_DIR/actions"
TEST_NEW_DIGEST=sha256:aaaaaaaaaaaa0000 OPENROUTER_API_KEY=synthetic-existing \
    sh "$TEST_DIR/update.sh" </dev/null > "$TEST_DIR/output" 2>&1
grep -q 'Already on latest version' "$TEST_DIR/output"
grep -q '^exec maicro maicro-migrate' "$TEST_DIR/actions"
if [ -e "$TEST_DIR/actions" ] && grep -q '^run -d' "$TEST_DIR/actions"; then
    echo "Updater recreated an unchanged container." >&2
    exit 1
fi

rm "$TEST_DIR/actions"
if TEST_PACK_FAIL=1 sh "$TEST_DIR/update.sh" </dev/null > "$TEST_DIR/output" 2>&1; then
    echo "Updater accepted an invalid migration pack." >&2
    exit 1
fi
grep -q 'migration pack could not be validated' "$TEST_DIR/output"
if grep -q '^stop ' "$TEST_DIR/actions"; then
    echo "Updater stopped the existing container before validating migrations." >&2
    exit 1
fi
rm "$TEST_DIR/actions"
if TEST_NEW_DIGEST=sha256:aaaaaaaaaaaa0000 TEST_MIGRATION_FAIL=1 \
    OPENROUTER_API_KEY=synthetic-existing sh "$TEST_DIR/update.sh" </dev/null > "$TEST_DIR/output" 2>&1; then
    echo "Updater ignored a migration failure on an unchanged image." >&2
    exit 1
fi
grep -q 'Instance migrations failed' "$TEST_DIR/output"
rm "$TEST_DIR/actions"
for failed in updater maintenance; do
    if TEST_FETCH_FAIL="$failed" sh "$TEST_DIR/update.sh" -y </dev/null > "$TEST_DIR/output" 2>&1; then
        echo "Updater accepted a failed $failed download." >&2
        exit 1
    fi
    grep -q 'ERROR: Failed to download update script' "$TEST_DIR/output"
    test ! -e "$TEST_DIR/actions"
done
for invalid in updater maintenance; do
    if TEST_INVALID_SCRIPT="$invalid" sh "$TEST_DIR/update.sh" -y </dev/null > "$TEST_DIR/output" 2>&1; then
        echo "Updater accepted an invalid $invalid script." >&2
        exit 1
    fi
    grep -q 'ERROR: Invalid update script' "$TEST_DIR/output"
    test ! -e "$TEST_DIR/actions"
done
printf '#!/bin/sh\nexit 42\n' > "$TEST_DIR/remote-updater.sh"
if sh "$TEST_DIR/update.sh" </dev/null > "$TEST_DIR/output" 2>&1; then
    echo "Updater ignored the downloaded script's failure." >&2
    exit 1
else
    test "$?" -eq 42
fi
test -z "$(find "$TEST_DIR" -maxdepth 1 -type d -name 'maicro-update.*' -print)"

mkdir -p "$TEST_DIR/removal/data"
cp "$INSTALLER_DIR/remove.sh" "$TEST_DIR/removal/remove.sh"
touch "$TEST_DIR/removal/update.sh" "$TEST_DIR/removal/data/.test"
printf 'y\nn\n' | sh "$TEST_DIR/removal/remove.sh" > "$TEST_DIR/output"
test -f "$TEST_DIR/removal/data/.test"
test -f "$TEST_DIR/removal/remove.sh"
test -f "$TEST_DIR/removal/update.sh"
sh "$TEST_DIR/removal/remove.sh" --force > "$TEST_DIR/output"
test ! -e "$TEST_DIR/removal"
grep -q 'Persisted data directory removed' "$TEST_DIR/output"

mkdir -p "$TEST_DIR/removal/data"
cp "$INSTALLER_DIR/remove.sh" "$TEST_DIR/removal/remove.sh"
touch "$TEST_DIR/removal/update.sh" "$TEST_DIR/removal/data/.test"
printf 'y\ny\n' | sh "$TEST_DIR/removal/remove.sh" > "$TEST_DIR/output"
test ! -e "$TEST_DIR/removal"

mkdir -p "$TEST_DIR/unrecognized/data"
cp "$INSTALLER_DIR/remove.sh" "$TEST_DIR/unrecognized/remove.sh"
touch "$TEST_DIR/unrecognized/data/.test"
if sh "$TEST_DIR/unrecognized/remove.sh" --force > "$TEST_DIR/output" 2>&1; then
    echo "Removal accepted an unrecognized data directory." >&2
    exit 1
fi
test -f "$TEST_DIR/unrecognized/data/.test"
grep -q 'update.sh is missing' "$TEST_DIR/output"

echo "Docker maintenance tests passed."
