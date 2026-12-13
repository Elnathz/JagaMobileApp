#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/preflight.sh"

docker() {
    [[ "$1" == inspect ]] || return 1
    local format="$5" container="$6" health
    # Docker rejects direct access to a missing Health key.
    [[ "$format" == *'index .State "Health"'* ]] || return 1
    case "$container" in
        no_healthcheck) health=none ;;
        healthy) health=healthy ;;
        unhealthy) health=unhealthy ;;
        *) return 1 ;;
    esac
    printf '%064d running %s 0\n' 1 "$health"
}

export PULIH_CONTAINERS='no_healthcheck healthy'
snapshot="$(jaga_pulih_snapshot)"
[[ "$snapshot" == *'running none 0'* && "$snapshot" == *'running healthy 0'* ]]
export PULIH_CONTAINERS='unhealthy'
if (jaga_pulih_snapshot >/dev/null 2>&1); then
    echo 'ERROR: unhealthy container was accepted' >&2
    exit 1
fi
echo 'PASS: healthy and absent healthchecks accepted; unhealthy rejected'
