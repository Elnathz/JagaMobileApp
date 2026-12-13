#!/usr/bin/env bash
set +x
set -euo pipefail
cd "$(dirname "$0")/.."

project=${JAGA_PROJECT:-jaga-fixture}
case "$project" in
  jaga-fixture|jaga-release-test) ;;
  *) echo "Expected an isolated JAGA fixture project" >&2; exit 1 ;;
esac
compose=(docker compose -p "$project" --env-file infra/env/release.env -f infra/docker-compose.prod.yml)
admin_psql() {
  "${compose[@]}" exec -T db sh -ec 'test "$POSTGRES_USER" = jaga_admin; test "$POSTGRES_DB" = jaga_fixture; exec psql -Xq -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
}

read_password() {
  local var=$1 role=$2 file=$3 url regex
  url=$(sed -n "s/^$var=//p" "$file" | tr -d '\r')
  regex="^postgres://$role:([a-fA-F0-9]{32,128})@db:5432/jaga_fixture$"
  [[ "$url" =~ $regex ]] || { echo "Invalid fixture connection settings in $file" >&2; return 1; }
  printf '%s' "${BASH_REMATCH[1]}"
}

case "${1:-}" in
  provision)
    migrator=$(read_password MIGRATION_DATABASE_URL jaga_migrator infra/env/migrate.env)
    runtime=$(read_password DATABASE_URL jaga_runtime infra/env/api.env)
    [[ "$migrator" != "$runtime" ]] || { echo "Database roles require distinct credentials" >&2; exit 1; }
    {
      printf "\\set migrator_pw %s\n\\set runtime_pw %s\n" "$migrator" "$runtime"
      cat infra/db_roles.sql
    } | admin_psql >/dev/null 2>&1 || { echo "JAGA role provisioning failed" >&2; exit 1; }
    ;;
  finalize)
    # Assert metadata, ownership and effective permissions from the database.
    admin_psql <<'SQL'
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM pg_roles
        WHERE rolname IN ('jaga_migrator', 'jaga_runtime')
          AND (rolsuper OR rolcreatedb OR rolcreaterole OR rolreplication OR rolbypassrls)
    ) OR EXISTS (
        SELECT 1 FROM pg_auth_members
        WHERE member IN ('jaga_migrator'::regrole, 'jaga_runtime'::regrole)
    ) OR has_schema_privilege('jaga_runtime', 'public', 'CREATE')
      OR has_database_privilege('jaga_runtime', current_database(), 'CREATE')
      OR NOT has_table_privilege('jaga_runtime', 'public._sqlx_migrations', 'SELECT')
      OR has_table_privilege('jaga_runtime', 'public._sqlx_migrations', 'INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
      OR NOT has_table_privilege('jaga_runtime', 'public.communities', 'INSERT')
      OR NOT has_table_privilege('jaga_runtime', 'public.trust_keys', 'INSERT')
      OR EXISTS (
          SELECT 1 FROM pg_tables
          WHERE schemaname = 'public' AND tableowner <> 'jaga_migrator'
      )
    THEN
        RAISE EXCEPTION 'JAGA database role or migration ownership check failed';
    END IF;
END
$$;
SQL
    ;;
  *)
    echo "Usage: $0 provision|finalize" >&2
    exit 2
    ;;
esac
