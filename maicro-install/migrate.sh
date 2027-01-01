#!/bin/bash
set -euo pipefail

CONFIG_LOCAL=/app/data/userdata/project/config/config.local.json
. /usr/local/lib/maicro-container-secrets.sh
ROOT_INSTANCE="${ROOT_INSTANCE:-$(get_secret ROOT_INSTANCE root)}"
ROOT_KEY="${ROOT_KEY:-$(get_secret ROOT_KEY rootg2a)}"
export ROOT_INSTANCE ROOT_KEY
MAICRO_MIGRATION_URL="${MAICRO_BOOTSTRAP_URL:-http://127.0.0.1:3456}"
export MAICRO_MIGRATION_URL
umask 077

flock -w 300 /app/data/migrations.lock \
    deno run --allow-read=/app/migrations --allow-env=ROOT_INSTANCE,ROOT_KEY,MAICRO_MIGRATION_URL \
    --allow-net=127.0.0.1:3456,localhost:3457 /app/migrate.ts /app/migrations 2>&1 | tee -a /app/data/migrations.log
