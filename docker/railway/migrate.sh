#!/usr/bin/env bash
set -euo pipefail
: "${DATABASE_URL:?DATABASE_URL is required}"
sqlx database create --database-url "$DATABASE_URL" || true
sqlx migrate run --source /app/migrations --database-url "$DATABASE_URL"
