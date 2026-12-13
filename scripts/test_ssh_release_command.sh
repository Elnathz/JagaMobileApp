#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

sha=$(printf '%064d' 1)
digest=$(printf '%064d' 2)
valid="deploy-fixture $sha sha256:$digest"
[[ "$(bash scripts/validate_ssh_release.sh "$valid")" == "$sha sha256:$digest" ]]
for input in "" "deploy-live $sha sha256:$digest" "deploy-fixture $sha sha256:$digest;id" \
    "deploy-fixture short sha256:$digest" "deploy-fixture $sha sha256:invalid" \
    "deploy-fixture $sha sha256:$digest extra"; do
    if bash scripts/validate_ssh_release.sh "$input" >/dev/null 2>&1; then
        printf 'invalid SSH command was accepted\n' >&2
        exit 1
    fi
done
echo 'PASS: fixture command accepted; invalid and live commands rejected'
