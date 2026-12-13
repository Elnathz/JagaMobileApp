#!/usr/bin/env bash
set -euo pipefail

# Non-destructive PostgreSQL backup and isolated restore verification (WBS 4.03.2 / 3.10.2).
# Compares source vs restored migrations (version, checksum, success), table list, and row counts.
# Usage:
#   DATABASE_URL="postgres://user:pass@127.0.0.1:5432/jaga_fixture?sslmode=disable" ./scripts/backup_restore_verify.sh

if [[ -z "${DATABASE_URL:-}" ]]; then
  echo "ERROR: DATABASE_URL must be set" >&2
  exit 1
fi

for cmd in pg_dump pg_restore psql diff; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: required command '$cmd' not found in PATH" >&2
    exit 1
  fi
done

TIMESTAMP="$(date -u +%Y%m%dT%H%M%SZ)"
RAND_HEX="$(od -An -tx1 -N4 /dev/urandom | tr -d ' \n')"
TMP_DIR="$(mktemp -d)"
DUMP_FILE="${TMP_DIR}/jaga_backup_${TIMESTAMP}_${RAND_HEX}.dump"
RESTORE_DB="jaga_restore_verify_${TIMESTAMP,,}_${RAND_HEX}"
RESTORE_DB_CREATED=0

URL_BASE="${DATABASE_URL%%\?*}"
URL_QUERY=""
if [[ "${DATABASE_URL}" == *\?* ]]; then
  URL_QUERY="?${DATABASE_URL#*\?}"
fi
ADMIN_URL="${URL_BASE%/*}/postgres${URL_QUERY}"
RESTORE_URL="${URL_BASE%/*}/${RESTORE_DB}${URL_QUERY}"

cleanup() {
  if [[ "${RESTORE_DB_CREATED}" -eq 1 ]]; then
    psql "${ADMIN_URL}" -v ON_ERROR_STOP=1 -c "DROP DATABASE IF EXISTS \"${RESTORE_DB}\";" >/dev/null 2>&1 || true
  fi
  rm -rf "${TMP_DIR}"
}
trap cleanup EXIT

capture_manifest() {
  local target_url="$1"
  local prefix="$2"

  psql "${target_url}" -v ON_ERROR_STOP=1 -t -A -c \
    "SELECT version || '|' || encode(checksum, 'hex') || '|' || success FROM _sqlx_migrations ORDER BY version;" \
    > "${TMP_DIR}/${prefix}_migrations.txt"

  psql "${target_url}" -v ON_ERROR_STOP=1 -t -A -c \
    "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE' ORDER BY table_name;" \
    > "${TMP_DIR}/${prefix}_tables.txt"

  psql "${target_url}" -v ON_ERROR_STOP=1 -t -A -c \
    "SELECT 'communities|' || (SELECT COUNT(*) FROM communities)
     UNION ALL SELECT 'areas|' || (SELECT COUNT(*) FROM areas)
     UNION ALL SELECT 'households|' || (SELECT COUNT(*) FROM households)
     UNION ALL SELECT 'residents|' || (SELECT COUNT(*) FROM residents)
     UNION ALL SELECT 'accounts|' || (SELECT COUNT(*) FROM accounts)
     UNION ALL SELECT 'server_trust_keys|' || (SELECT COUNT(*) FROM server_trust_keys)
     UNION ALL SELECT 'paper_transcriptions|' || (SELECT COUNT(*) FROM paper_transcriptions)
     ORDER BY 1;" \
    > "${TMP_DIR}/${prefix}_counts.txt"
}

echo "[1/5] Capturing source schema & row-count manifest..."
capture_manifest "${DATABASE_URL}" "source"

echo "[2/5] Taking custom-format backup from source database..."
pg_dump --format=custom --no-owner --no-privileges --file="${DUMP_FILE}" "${DATABASE_URL}"
if [[ ! -s "${DUMP_FILE}" ]]; then
  echo "ERROR: backup dump file is empty" >&2
  exit 1
fi
DUMP_SIZE="$(wc -c < "${DUMP_FILE}")"
echo "      Backup created (${DUMP_SIZE} bytes)"

echo "[3/5] Creating isolated restore database '${RESTORE_DB}'..."
psql "${ADMIN_URL}" -v ON_ERROR_STOP=1 -c "CREATE DATABASE \"${RESTORE_DB}\";" >/dev/null
RESTORE_DB_CREATED=1

echo "[4/5] Restoring backup into '${RESTORE_DB}'..."
pg_restore --no-owner --no-privileges --exit-on-error --dbname="${RESTORE_URL}" "${DUMP_FILE}"

echo "[5/5] Comparing restored migrations, tables, and row counts against source..."
capture_manifest "${RESTORE_URL}" "restored"

diff -u "${TMP_DIR}/source_migrations.txt" "${TMP_DIR}/restored_migrations.txt"
diff -u "${TMP_DIR}/source_tables.txt" "${TMP_DIR}/restored_tables.txt"
diff -u "${TMP_DIR}/source_counts.txt" "${TMP_DIR}/restored_counts.txt"

MIGRATION_COUNT="$(wc -l < "${TMP_DIR}/restored_migrations.txt" | tr -d ' ')"
TABLE_COUNT="$(wc -l < "${TMP_DIR}/restored_tables.txt" | tr -d ' ')"
echo "OK: isolated restore matches source (migrations=${MIGRATION_COUNT}, public_tables=${TABLE_COUNT}, dump_bytes=${DUMP_SIZE})."
