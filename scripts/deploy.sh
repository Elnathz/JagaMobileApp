#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/preflight.sh"

[[ "$#" -eq 1 ]] || jaga_die "usage: bash scripts/deploy.sh EXPECTED_HOSTNAME"
jaga_setup "$1"
jaga_lock
jaga_load_release infra/env/release.env
jaga_verify_checkout
jaga_verify_resources
jaga_no_tooling
pulih_before="$(jaga_pulih_snapshot)"
jaga_capacity

initial=0
if [[ -e "$state_dir/current.env" ]]; then
    jaga_private_file "$state_dir/current.env"
else
    initial=1
fi
existing_volume="$(docker volume ls -q --filter 'label=com.docker.compose.project=jaga-fixture')"

"${compose[@]}" pull db migrate api
jaga_verify_image
if (( initial )); then
    "${compose[@]}" --profile tooling pull seed
fi
[[ "$(jaga_pulih_snapshot)" == "$pulih_before" ]] ||
    jaga_die "Pulih serving state changed before release"

api_attempted=0
partial_backup=
deploy_exit() {
    local result=$?
    if [[ -n "$partial_backup" ]]; then
        rm -f -- "$partial_backup"
    fi
    if (( result != 0 && api_attempted )); then
        "${compose[@]}" stop api >&2 || printf 'ERROR: could not stop fixture API\n' >&2
    fi
    if (( result != 0 )); then
        printf 'Fixture deployment stopped. Review the last failed step and the release state.\n' >&2
    fi
    exit "$result"
}
trap deploy_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

"${compose[@]}" stop api
"${compose[@]}" up -d --wait --wait-timeout 120 --no-deps --no-recreate db
"${compose[@]}" exec -T db sh -ec 'test "$POSTGRES_USER" = jaga_admin && test "$POSTGRES_DB" = jaga_fixture' ||
    jaga_die "existing Postgres does not match the dedicated fixture database"

if [[ -n "$existing_volume" ]]; then
    partial_backup="$(mktemp "$state_dir/.pre-deploy.XXXXXXXX")"
    "${compose[@]}" exec -T db sh -c \
        'exec pg_dump --format=custom --username "$POSTGRES_USER" --dbname "$POSTGRES_DB"' \
        > "$partial_backup"
    [[ -s "$partial_backup" ]] || jaga_die "fixture backup is empty"
    "${compose[@]}" exec -T db pg_restore --list < "$partial_backup" > /dev/null
    backup="$state_dir/pre-deploy-$(date -u +%Y%m%dT%H%M%SZ)-${partial_backup##*.}.dump"
    mv -- "$partial_backup" "$backup"
    partial_backup=
    printf 'Fixture pre-deploy backup: %s (%s bytes)\n' "$backup" "$(wc -c < "$backup")"
fi

bash scripts/provision_db_roles.sh provision
"${compose[@]}" run --rm -T --no-deps migrate
if (( initial )); then
    "${compose[@]}" --profile tooling run --rm -T --no-deps seed
fi
bash scripts/provision_db_roles.sh finalize

api_attempted=1
"${compose[@]}" up -d --wait --wait-timeout 120 --no-deps api
jaga_verify_resources
jaga_connect_public_edge
jaga_smoke
[[ "$(jaga_pulih_snapshot)" == "$pulih_before" ]] ||
    jaga_die "Pulih serving state changed during fixture deployment"
jaga_record_release deploy
