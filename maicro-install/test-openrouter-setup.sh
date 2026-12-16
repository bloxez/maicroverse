#!/bin/sh
set -eu

TEST_DIR=$(mktemp -d)
trap 'rm -f "$TEST_DIR/docker" "$TEST_DIR/curl" "$TEST_DIR/sleep" "$TEST_DIR/maicro-cli" "$TEST_DIR/actions" "$TEST_DIR/key" "$TEST_DIR/output" "$TEST_DIR/install/update.sh" "$TEST_DIR/install/remove.sh" "$TEST_DIR/install/docker-maintenance.sh" "$TEST_DIR/install/config/config.platform.json" "$TEST_DIR/without-key/update.sh" "$TEST_DIR/without-key/remove.sh" "$TEST_DIR/without-key/docker-maintenance.sh" "$TEST_DIR/without-key/config/config.platform.json"; rmdir "$TEST_DIR/install/config" "$TEST_DIR/install/data" "$TEST_DIR/install" "$TEST_DIR/without-key/config" "$TEST_DIR/without-key/data" "$TEST_DIR/without-key" "$TEST_DIR" 2>/dev/null || true' EXIT
INSTALLER_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
SETUP="$INSTALLER_DIR/../create-mv.sh"
export TEST_DIR SETUP
PATH="$TEST_DIR:$PATH"
export PATH

cat > "$TEST_DIR/docker" <<'EOF'
#!/bin/sh
case "$1" in
    info|pull) exit 0 ;;
    inspect)
        case "$2" in
            '--format={{.Id}}') echo sha256:synthetic ;;
            *) exit 1 ;;
        esac
        ;;
    ps) exit 0 ;;
    run)
        printf '%s\n' "$*" >> "$TEST_DIR/actions"
        printf '%s' "${OPENROUTER_API_KEY:-}" > "$TEST_DIR/key"
        ;;
    exec)
        if [ "${3:-}" = "test" ]; then exit 0; fi
        bash "$SETUP"
        ;;
    *) exit 1 ;;
esac
EOF
cat > "$TEST_DIR/curl" <<'EOF'
#!/bin/sh
if [ "${3:-}" = "-o" ]; then
    case "$2" in
        *docker-maintenance.sh) printf '%s\n' 'check_storage() { :; }' 'offer_image_cleanup() { :; }' 'save_previous_image() { :; }' > "$4" ;;
        *config.platform.json) printf '{}\n' > "$4" ;;
        *remove.sh) printf '#!/bin/sh\n' > "$4" ;;
        *) exit 1 ;;
    esac
fi
EOF
cat > "$TEST_DIR/maicro-cli" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$TEST_DIR/actions"
EOF
printf '#!/bin/sh\nexit 0\n' > "$TEST_DIR/sleep"
chmod +x "$TEST_DIR/docker" "$TEST_DIR/curl" "$TEST_DIR/maicro-cli" "$TEST_DIR/sleep"

# Run the real installer with a pseudo-terminal; Docker and CLI calls are stubs.
(
    printf 'y\n'
    /bin/sleep 1
    printf 'synthetic-openrouter-key\n'
) | env -u OPENROUTER_API_KEY ROOT_INSTANCE=root ROOT_KEY=test \
    script -q -e -c "sh '$INSTALLER_DIR/run.sh' '$TEST_DIR/install'" /dev/null > "$TEST_DIR/output"
test "$(cat "$TEST_DIR/key")" = "synthetic-openrouter-key"
awk '
    /^  HTTP:/ { section = "http"; http = NR }
    /^  HTTPS:/ { section = "https"; https = NR }
    /^Commands:/ { section = "commands"; commands = NR }
    /http:\/\/localhost:4321\/ide/ && section == "http" { http_ide++ }
    /http:\/\/localhost:4321\/canvas/ && section == "http" { http_canvas++ }
    /http:\/\/localhost:4321\/graphql/ && section == "http" { http_graphql++ }
    /https:\/\/localhost:443\/ide/ && section == "https" { https_ide++ }
    /https:\/\/localhost:443\/graphql/ && section == "https" { https_graphql++ }
    /^  Accounts:/ && section == "commands" && /docker exec maicro canvas-credentials/ { accounts = NR }
    /^  Update:/ && section == "commands" { update = NR }
    END {
        if (!(http < https && https < commands && commands < accounts && accounts < update &&
              http_ide == 1 && http_canvas == 1 && http_graphql == 1 && https_ide == 1 && https_graphql == 1)) exit 1
    }
' "$TEST_DIR/output"
grep -q 'SecretUpdate(key: "OPENROUTER_API_KEY", value: "", service: "OpenRouter", description: "AI models", useEnvironment: true)' "$TEST_DIR/actions"
if grep -q 'synthetic-openrouter-key' "$TEST_DIR/actions"; then
    echo "The API key appeared in a Docker or GraphQL argument." >&2
    exit 1
fi

: > "$TEST_DIR/actions"
(
    printf 'y\n'
    /bin/sleep 1
    printf '\n'
) | env -u OPENROUTER_API_KEY ROOT_INSTANCE=root ROOT_KEY=test \
    script -q -e -c "sh '$INSTALLER_DIR/run.sh' '$TEST_DIR/without-key'" /dev/null > "$TEST_DIR/output"
test ! -s "$TEST_DIR/key"
if grep -q 'SecretUpdate(key: "OPENROUTER_API_KEY"' "$TEST_DIR/actions"; then
    echo "A key was registered when the environment variable was absent." >&2
    exit 1
fi
grep -q 'No OPENROUTER_API_KEY' "$TEST_DIR/output"

echo "OpenRouter installer tests passed."
