#!/usr/bin/env bash
set -euo pipefail

# Run only on a disposable fixture project. The release image is supplied by CI.
: "${JAGA_IMAGE_REF:?Set JAGA_IMAGE_REF to the local image under test}"
export JAGA_PROJECT=jaga-release-test
export JAGA_HOST_PORT=58141
unset DATABASE_URL
python=${JAGA_PYTHON:-python3}
cd "$(dirname "$0")/.."

env_dir=infra/env
mkdir -p "$env_dir"
umask 077
for file in release db migrate api; do
  [[ ! -e "$env_dir/$file.env" ]] || { echo "Fixture env already exists" >&2; exit 1; }
done
compose=(docker compose -p "$JAGA_PROJECT" --env-file "$env_dir/release.env" -f infra/docker-compose.prod.yml)
cleanup() {
  "${compose[@]}" down >/dev/null 2>&1 || true
  docker volume rm "${JAGA_PROJECT}_postgres_data" >/dev/null 2>&1 || true
  for file in release db migrate api; do rm -f "$env_dir/$file.env"; done
}
[[ -z "$(docker ps -aq --filter "label=com.docker.compose.project=$JAGA_PROJECT")" ]] || exit 1
if docker volume inspect "${JAGA_PROJECT}_postgres_data" >/dev/null 2>&1; then exit 1; fi
trap cleanup EXIT

admin=$(openssl rand -hex 24)
migrator=$(openssl rand -hex 24)
runtime=$(openssl rand -hex 24)
signing=$(openssl rand -hex 32)
demo=$(openssl rand -hex 24)
key_id=$("$python" -c 'import uuid; print(uuid.uuid4())')
printf 'JAGA_IMAGE_REF=%s\n' "$JAGA_IMAGE_REF" > "$env_dir/release.env"
printf 'POSTGRES_USER=jaga_admin\nPOSTGRES_PASSWORD=%s\nPOSTGRES_DB=jaga_fixture\n' "$admin" > "$env_dir/db.env"
printf 'MIGRATION_DATABASE_URL=postgres://jaga_migrator:%s@db:5432/jaga_fixture\nDEMO_SEED_PASSWORD=%s\nLEASE_SIGNING_KEY_ID=%s\nLEASE_SIGNING_KEY_HEX=%s\n' "$migrator" "$demo" "$key_id" "$signing" > "$env_dir/migrate.env"
printf 'DATABASE_URL=postgres://jaga_runtime:%s@db:5432/jaga_fixture\nLEASE_SIGNING_KEY_ID=%s\nLEASE_SIGNING_KEY_HEX=%s\n' "$runtime" "$key_id" "$signing" > "$env_dir/api.env"

# Keep resolved environment out of CI logs.
"${compose[@]}" config --format json | "$python" -c '
import json, sys
s = json.load(sys.stdin)["services"]
assert "build" not in s["api"]
assert "ports" not in s["db"]
assert s["api"]["depends_on"]["migrate"]["condition"] == "service_completed_successfully"
assert s["api"]["read_only"] and s["api"]["user"] == "10001:10001"
assert "/ready" in " ".join(s["api"]["healthcheck"]["test"])
assert "POSTGRES_PASSWORD" not in s["api"]["environment"]
assert "MIGRATION_DATABASE_URL" not in s["api"]["environment"]
assert "DATABASE_URL" not in s["db"]["environment"]
assert "DATABASE_URL" not in s["migrate"]["environment"]
for service, mib in (("db", 640), ("api", 384), ("migrate", 192)):
    assert str(s[service]["mem_limit"]).lower() in (str(mib * 1024 * 1024), f"{mib}m")
assert [float(s[n]["cpus"]) for n in ("db", "api", "migrate")] == [0.5, 0.5, 0.25]
'
"${compose[@]}" up -d --wait db
db_id=$("${compose[@]}" ps -q db)
db_hash=$("${compose[@]}" config --hash db | awk '$1 == "db" {print $2}')
[[ -n "$db_hash" && "$db_hash" == "$(docker inspect "$db_id" --format '{{index .Config.Labels "com.docker.compose.config-hash"}}')" ]]
bash scripts/provision_db_roles.sh provision
"${compose[@]}" up -d --wait api
bash scripts/provision_db_roles.sh finalize
api_id=$("${compose[@]}" ps -q api)
docker inspect "$api_id" --format '{{.HostConfig.Memory}} {{.HostConfig.NanoCpus}} {{.HostConfig.ReadonlyRootfs}}' | grep -qx '402653184 500000000 true'
"${compose[@]}" --profile tooling run --rm -T --no-deps seed

curl -fsS http://127.0.0.1:58141/health | "$python" -c 'import json,sys; assert json.load(sys.stdin)["status"] == "ok"'
curl -fsS http://127.0.0.1:58141/ready | "$python" -c 'import json,sys; v=json.load(sys.stdin); assert v["status"] == "ready" and v["mode"] == "fixture"'
curl -fsS http://127.0.0.1:58141/api/v1/public/volcanoes | "$python" -c 'import json,sys; v=json.load(sys.stdin); assert v["data"] and v["meta"]["mode"] == "fixture"'
"${compose[@]}" exec -T api sh -ec 'test "$(id -u)" = 10001 && test ! -w /app'
"${compose[@]}" stop api
"${compose[@]}" exec -T db sh -ec 'export DATABASE_URL="postgres://$POSTGRES_USER:$POSTGRES_PASSWORD@127.0.0.1:5432/$POSTGRES_DB"; bash -s' < scripts/backup_restore_verify.sh
echo "Compose fixture, database roles, migrations, API and isolated restore passed"
