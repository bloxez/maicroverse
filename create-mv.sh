#!/usr/bin/env bash
set -euo pipefail

INSTANCE_ID="maicroverse"
INSTANCE_KEY="maicrog2a"
REPO_URL="https://github.com/bloxez/maicroverse"
REPO_BRANCH="main"
COURSES_URL="${REPO_URL}/tree/${REPO_BRANCH}/courses"
EXTENSIONS_URL="${REPO_URL}/tree/${REPO_BRANCH}/extensions"
FILE_STORAGE_URL="${REPO_URL}/tree/${REPO_BRANCH}/file_storage"

log() {
  printf "[create-mv] %s\n" "$*"
}

fail() {
  printf "[create-mv] ERROR: %s\n" "$*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || fail "Required command not found: $1"
}

escape_graphql_string() {
  local s
  s="$(cat)"
  s=${s//\\/\\\\}
  s=${s//"/\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\r'/\\r}
  s=${s//$'\t'/\\t}
  printf '%s' "${s}"
}

resolve_mc_cmd() {
  command -v maicro-cli >/dev/null 2>&1 && {
    MC=(maicro-cli)
    return
  }

  fail "maicro-cli was not found in this runtime. Run this inside the maicro container shell."
}

mc_run() {
  "${MC[@]}" "$@"
}

ensure_project() {
  local create_output

  set +e
  create_output="$(mc_run project create --id "${INSTANCE_ID}" --key "${INSTANCE_KEY}" 2>&1)"
  local create_rc=$?
  set -e

  if [[ ${create_rc} -eq 0 ]]; then
    log "Created instance '${INSTANCE_ID}'."
    mc_run gql run --project "${ROOT_INSTANCE}" --gql \
      'mutation { InstanceDescriptionSet(id: "maicroverse", description: "An expanding library of learning and training resources.") { id } }' >/dev/null
  elif printf '%s' "${create_output}" | grep -qiE "already exists|duplicate|exists"; then
    log "Instance '${INSTANCE_ID}' already exists. Continuing."
  else
    printf '%s\n' "${create_output}" >&2
    fail "Could not create instance '${INSTANCE_ID}'."
  fi

  mc_run project set-key --id "${INSTANCE_ID}" --key "${INSTANCE_KEY}" >/dev/null
  mc_run config default-instance --action set --project "${INSTANCE_ID}" >/dev/null || true
  log "Configured local CLI key/default instance for '${INSTANCE_ID}'."
}

sync_courses() {
  log "Importing courses from ${COURSES_URL} -> scripts/courses."

  local mutation
  mutation="mutation { PrjImportFolderFromUrl(url: \"${COURSES_URL}\", targetFolder: \"scripts/courses\") }"
  mc_run gql run --project "${INSTANCE_ID}" --gql "${mutation}" >/dev/null

  log "Imported courses (a .git marker was written to scripts/courses for future sync)."
}

sync_extensions() {
  log "Importing extensions from ${EXTENSIONS_URL} -> scripts/extensions."

  local mutation
  mutation="mutation { PrjImportFolderFromUrl(url: \"${EXTENSIONS_URL}\", targetFolder: \"scripts/extensions\") }"
  mc_run gql run --project "${INSTANCE_ID}" --gql "${mutation}" >/dev/null

  log "Imported extensions (a .git marker was written to scripts/extensions for future sync)."
}

sync_file_storage() {
  log "Importing file_storage from ${FILE_STORAGE_URL} -> maicroverse/*."

  local mutation
  mutation="mutation { FolderFetchFromUrl(url: \"${FILE_STORAGE_URL}\", path: \"maicroverse\", overwrite: true) { id path } }"
  mc_run gql run --project "${INSTANCE_ID}" --gql "${mutation}" >/dev/null

  log "Imported storage files."
}

load_config_sections() {
  PROVIDERS_JSON='{"openrouter":{"enabled":true,"baseUrl":"https://openrouter.ai/api/v1","apiKeySecretName":"OPENROUTER_API_KEY"}}'
  MODELS_JSON='{"vision":{"provider":"openrouter","model":"google/gemma-4-26b-a4b-it","cost_prompt":0.06,"cost_completion":0.33,"pricing_source":"openrouter","pricing_fetched_at":"2026-07-10"},"ocr":{"provider":"openrouter","model":"google/gemma-4-26b-a4b-it","cost_prompt":0.06,"cost_completion":0.33,"pricing_source":"openrouter","pricing_fetched_at":"2026-07-10"},"embedding":{"provider":"openrouter","model":"openai/text-embedding-3-small","dimensions":1536,"cost_prompt":0.02,"cost_completion":0,"pricing_source":"openrouter","pricing_fetched_at":"2026-06-17"},"completion":{"provider":"openrouter","model":"google/gemma-4-26b-a4b-it","cost_prompt":0.06,"cost_completion":0.33,"pricing_source":"openrouter","pricing_fetched_at":"2026-07-10"},"transcribe":{"provider":"openrouter","model":"openai/whisper-1","cost_prompt":6,"cost_completion":0,"pricing_source":"openrouter","pricing_fetched_at":"2026-06-17","cost_audio_per_minute":0.006}}'
}

configure_features() {
  # Imports run server-side, so the instance allowlist must permit outbound fetch before syncing.
  local features_json='{"fetchAllowedHosts":"*"}'
  local mutation
  mutation="mutation { ConfigOptionSet(key: \"Features\", value: \"\"\"${features_json}\"\"\") }"

  mc_run gql run --project "${INSTANCE_ID}" --gql "${mutation}" >/dev/null
  log "Set 'Features.fetchAllowedHosts' to '*' for '${INSTANCE_ID}'."
}

configure_openrouter() {
  if [[ -n "${OPENROUTER_API_KEY:-}" ]]; then
    local secret_mutation
    secret_mutation='mutation { SecretUpdate(key: "OPENROUTER_API_KEY", value: "", service: "OpenRouter", description: "AI models", useEnvironment: true) }'
    mc_run gql run --project "${INSTANCE_ID}" --gql "${secret_mutation}" >/dev/null
    log "Registered OPENROUTER_API_KEY as an environment-backed API key."
  else
    log "No OPENROUTER_API_KEY in the container environment; AI models will require a key."
  fi

  local maiql_json config_mutation
  maiql_json="{\"providers\":${PROVIDERS_JSON},\"models\":${MODELS_JSON}}"
  config_mutation="mutation { ConfigOptionSet(key: \"maiql\", value: \"\"\"${maiql_json}\"\"\") }"

  mc_run gql run --project "${INSTANCE_ID}" --gql "${config_mutation}" >/dev/null
  log "Updated 'maiql.providers' and 'maiql.models' in instance config."
}

main() {
  require_cmd curl
  require_cmd awk
  # Login shells can omit the Deno installation from the container's PATH.
  if ! command -v deno >/dev/null 2>&1 && [[ -x "${HOME}/.deno/bin/deno" ]]; then
    PATH="${HOME}/.deno/bin:${PATH}"
    export PATH
  fi
  require_cmd deno
  resolve_mc_cmd

  : "${ROOT_INSTANCE:?ROOT_INSTANCE is required in this runtime}"
  : "${ROOT_KEY:?ROOT_KEY is required in this runtime}"

  if [[ -z "${MAICRO_CLI_CONFIG:-}" ]]; then
    cli_config_dir="$(mktemp -d)"
    MAICRO_CLI_CONFIG="${cli_config_dir}/maicro-cli.config.json"
    trap 'rm -f -- "${MAICRO_CLI_CONFIG}"; rmdir -- "${cli_config_dir}"' EXIT
  fi
  export MAICRO_CLI_CONFIG

  deno eval '
    const path = Deno.env.get("MAICRO_CLI_CONFIG")!;
    let config: Record<string, unknown> = {};
    try {
      const info = Deno.lstatSync(path);
      if (!info.isFile) throw new Error("CLI config must be a regular file");
      Deno.chmodSync(path, 0o600);
      const parsed = JSON.parse(Deno.readTextFileSync(path));
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
        throw new Error("CLI config must be a JSON object");
      }
      config = parsed;
    } catch (error) {
      if (!(error instanceof Deno.errors.NotFound)) throw error;
    }
    const keys = config.instance_keys === undefined ? {} : config.instance_keys;
    if (!keys || typeof keys !== "object" || Array.isArray(keys) ||
        Object.values(keys).some((key) => typeof key !== "string")) {
      throw new Error("CLI config instance_keys must be an object of strings");
    }
    config.instance_keys = { ...keys, [Deno.env.get("ROOT_INSTANCE")!.trim()]: Deno.env.get("ROOT_KEY")! };
    Deno.writeTextFileSync(path, JSON.stringify(config, null, 2) + "\n", { mode: 0o600 });
  '

  log "Using CLI command: ${MC[*]}"

  log "Checking backend health and auto-detecting base URL if needed."
  local attempt
  for attempt in $(seq 1 15); do
    if mc_run system health >/dev/null 2>&1; then
      break
    fi
    if [[ ${attempt} -eq 15 ]]; then
      fail "Backend did not become healthy in time."
    fi
    log "Backend not ready yet, retrying (${attempt}/15)..."
    sleep 2
  done

  ensure_project
  load_config_sections
  configure_features

  sync_courses
  sync_extensions
  sync_file_storage
  configure_openrouter

  log "Completed. Instance '${INSTANCE_ID}' is ready."
}

main "$@"