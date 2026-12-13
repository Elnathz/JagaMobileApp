#!/usr/bin/env bash
set -euo pipefail

# Non-destructive PostgreSQL backup and isolated restore verification (WBS 4.03.2).
# Usage:
#   DATABASE_URL="postgres://user:pass@127.0.0.1:5432/jaga_fixture" ./scripts/backup_restore_verify.sh

if [[ -z "${DATABASE_URL:-}" ]]; then
  echo "ERROR: DATABASE_URL must be set" >&2
  exit 1
fi

for cmd in pg_dump pg_restore psql; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: required command '$cmd' not found in PATH" >&2
    exit 1
  fi
done

TIMESTAMP="$(date -u +%Y%m%dT%H%M%SZ)"
TMP_DIR="$(mktemp -d)"
DUMP_FILE="${TMP_DIR}/jaga_backup_${TIMESTAMP}.dump"
RESTORE_DB="jaga_restore_verify_${TIMESTAMP,,}"
ADMIN_URL="${DATABASE_URL%/*}/postgres"
RESTORE_URL="${DATABASE_URL%/*}/${RESTORE_DB}"

cleanup() {
  psql "${ADMIN_URL}" -v ON_ERROR_STOP=1 -c "DROP DATABASE IF EXISTS \"${RESTORE_DB}\";" >/dev/null 2>&1 || true
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

echo "[1/4] Taking custom-format backup from source database..."
pg_dump --format=custom --no-owner --no-privileges --file="${DUMP_FILE}" "${DATABASE_URL}"

if [[ ! -s "${DUMP_FILE}" ]]; then
  echo "ERROR: backup dump file is empty" >&2
  exit 1
fi
DUMP_SIZE="$(wc -c < "${DUMP_FILE}")"
echo "      Backup created (${DUMP_SIZE} bytes)"

echo "[2/4] Creating isolated restore verification database '${RESTORE_DB}'..."
psql "${ADMIN_URL}" -v ON_ERROR_STOP=1 -c "CREATE DATABASE \"${RESTORE_DB}\";" >/dev/null

echo "[3/4] Restoring backup into '${RESTORE_DB}'..."
pg_restore --no-owner --no-privileges --exit-on-error --dbname="${RESTORE_URL}" "${DUMP_FILE}"

echo "[4/4] Verifying restored schema and migration state..."
MIGRATION_COUNT="$(psql "${RESTORE_URL}" -t -A -c "SELECT COUNT(*) FROM _sqlx_migrations WHERE success = true;")"
TABLE_COUNT="$(psql "${RESTORE_URL}" -t -A -c "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = 'public';")"

if [[ "${MIGRATION_COUNT}" -lt 1 ]]; then
  echo "ERROR: expected >= 1 successful SQLx migration in restored DB, got ${MIGRATION_COUNT}" >&2
  exit 1
fi

if [[ "${TABLE_COUNT}" -lt 5 ]]; then
  echo "ERROR: expected >= 5 public tables in restored DB, got ${TABLE_COUNT}" >&2
  exit 1
fi

echo "OK: isolated restore verified (migrations=${MIGRATION_COUNT}, public_tables=${TABLE_COUNT}, dump_bytes=${DUMP_SIZE})."
