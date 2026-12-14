#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/preflight.sh"

[[ "$#" -eq 3 && ( "$2" == current || "$2" == previous ) && "$3" == --schema-compatible ]] ||
    jaga_die "usage: bash scripts/rollback.sh EXPECTED_HOSTNAME current|previous --schema-compatible"
jaga_setup "$1"
jaga_lock
jaga_load_release "$state_dir/$2.env"
jaga_verify_resources
jaga_no_tooling
pulih_before="$(jaga_pulih_snapshot)"

db_id="$("${compose[@]}" ps -q db)"
[[ -n "$db_id" && "$(docker inspect --type container --format '{{.State.Health.Status}}' "$db_id")" == healthy ]] ||
    jaga_die "rollback requires the existing healthy fixture DB"
"${compose[@]}" pull api
jaga_verify_image

api_attempted=0
rollback_exit() {
    local result=$?
    if (( result != 0 && api_attempted )); then
        "${compose[@]}" stop api >&2 || printf 'ERROR: could not stop fixture API\n' >&2
    fi
    exit "$result"
}
trap rollback_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

"${compose[@]}" stop api
api_attempted=1
"${compose[@]}" up -d --wait --wait-timeout 120 --no-deps api
jaga_verify_resources
jaga_connect_public_edge
jaga_smoke
[[ "$(jaga_pulih_snapshot)" == "$pulih_before" ]] ||
    jaga_die "Pulih serving state changed during fixture rollback"

release_tmp="$(mktemp "$state_dir/.release.XXXXXXXX")"
jaga_write_release "$release_tmp"
mv -f -- "$release_tmp" infra/env/release.env
jaga_record_release rollback
