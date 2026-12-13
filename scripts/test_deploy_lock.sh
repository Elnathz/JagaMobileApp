#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
source "$root/scripts/preflight.sh"
if (export JAGA_LOCK_INHERITED=1; exec 9>wrong-lock; jaga_lock >/dev/null 2>&1); then
    echo 'ERROR: unrelated inherited descriptor was accepted' >&2
    exit 1
fi
jaga_lock
export JAGA_LOCK_INHERITED=1
jaga_lock
if flock -n "$state_dir/deploy.lock" true; then
    echo 'ERROR: second deployment acquired the lock' >&2
    exit 1
fi
if (exec 9>&-; jaga_lock >/dev/null 2>&1); then
    echo 'ERROR: missing inherited lock was accepted' >&2
    exit 1
fi
echo 'PASS: inherited lock retained; concurrent and missing locks rejected'
