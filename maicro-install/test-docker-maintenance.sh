#!/bin/sh
set -eu

TEST_DIR=$(mktemp -d)
trap 'rm -f "$TEST_DIR/docker" "$TEST_DIR/df" "$TEST_DIR/curl" "$TEST_DIR/sleep" "$TEST_DIR/actions" "$TEST_DIR/output" "$TEST_DIR/key" "$TEST_DIR/update.sh" "$TEST_DIR/docker-maintenance.sh" "$TEST_DIR/config/config.platform.json" "$TEST_DIR/removal/remove.sh" "$TEST_DIR/removal/update.sh" "$TEST_DIR/removal/data/.test" "$TEST_DIR/unrecognized/remove.sh" "$TEST_DIR/unrecognized/data/.test"; rmdir "$TEST_DIR/removal/data" "$TEST_DIR/removal" "$TEST_DIR/unrecognized/data" "$TEST_DIR/unrecognized" "$TEST_DIR/config" "$TEST_DIR/data" "$TEST_DIR" 2>/dev/null || true' EXIT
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
    "inspect --format={{.Id}}") printf '%s\n' "${TEST_NEW_DIGEST:-sha256:bbbbbbbbbbbb0000}" ;;
    "inspect --format={{range .Config.Env}}{{println .}}{{end}}") printf 'OPENROUTER_API_KEY=%s\n' "${TEST_OLD_KEY:-synthetic-existing}" ;;
    pull*) printf '%s\n' "$*" >> "$TEST_DIR/actions" ;;
    stop*|rm*) printf '%s\n' "$*" >> "$TEST_DIR/actions" ;;
    run*)
        printf '%s\n' "$*" >> "$TEST_DIR/actions"
        printf '%s' "${OPENROUTER_API_KEY:-}" > "$TEST_DIR/key"
        ;;
    "ps -q") printf '%s\n' 'container-id' ;;
    "exec maicro") [ "$*" = "exec maicro test -f /app/data/canvas/ready" ] ;;
    *) exit 1 ;;
esac
EOF
cat > "$TEST_DIR/df" <<'EOF'
#!/bin/sh
printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
printf 'test 100 80 20 %s%% /\n' "$TEST_USAGE"
EOF
chmod +x "$TEST_DIR/docker" "$TEST_DIR/df"
printf '#!/bin/sh\n[ "$*" = "-fsS http://localhost:4321/health" ]\n' > "$TEST_DIR/curl"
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
export IMAGE
sh -c '. "$MAINTENANCE"; save_previous_image sha256:aaaaaaaaaaaa0000 sha256:bbbbbbbbbbbb0000 "$IMAGE"'
grep -q 'image tag sha256:aaaaaaaaaaaa0000 bloxez/maicro-g2a:maicro-backup-' "$TEST_DIR/actions"
rm "$TEST_DIR/actions"
sh -c '. "$MAINTENANCE"; save_previous_image sha256:aaaaaaaaaaaa0000 sha256:aaaaaaaaaaaa0000 "$IMAGE"'
test ! -e "$TEST_DIR/actions"
sh -c '. "$MAINTENANCE"; save_previous_image sha256:aaaaaaaaaaaa0000 sha256:bbbbbbbbbbbb0000 unrelated:latest' 2> "$TEST_DIR/output"
test ! -e "$TEST_DIR/actions"
grep -q 'will not be managed' "$TEST_DIR/output"

mkdir "$TEST_DIR/config" "$TEST_DIR/data"
touch "$TEST_DIR/config/config.platform.json"
cp "$MAINTENANCE" "$TEST_DIR/docker-maintenance.sh"
printf '#!/bin/sh\nexit 0\n' > "$TEST_DIR/sleep"
chmod +x "$TEST_DIR/sleep"
sed -n '/^cat > "\${DATA_DIR}\/update.sh" << .EOF./,/^EOF$/p' "$INSTALLER_DIR/run.sh" |
    sed '1d;$d' > "$TEST_DIR/update.sh"
(unset OPENROUTER_API_KEY; sh "$TEST_DIR/update.sh") </dev/null > "$TEST_DIR/output" 2>&1
grep -q 'OK: Update complete!' "$TEST_DIR/output"
grep -q 'Canvas credentials: docker exec maicro canvas-credentials' "$TEST_DIR/output"
grep -q '80% full' "$TEST_DIR/output"
grep -q 'image tag sha256:aaaaaaaaaaaa0000' "$TEST_DIR/actions"
grep -q '^run -d' "$TEST_DIR/actions"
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
(unset OPENROUTER_API_KEY; sh "$TEST_DIR/update.sh" -y) </dev/null > "$TEST_DIR/output" 2>&1
test "$(grep -c '^image rm' "$TEST_DIR/actions")" -eq 4
if grep '^image rm' "$TEST_DIR/actions" | grep -vE 'maicro-backup-2026010(1|2)000000-'; then
    echo "Updater removed an image outside the eligible backups." >&2
    exit 1
fi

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
if [ -e "$TEST_DIR/actions" ] && grep -q '^run -d' "$TEST_DIR/actions"; then
    echo "Updater recreated an unchanged container." >&2
    exit 1
fi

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
