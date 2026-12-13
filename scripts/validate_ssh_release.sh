#!/usr/bin/env bash
set -euo pipefail
[[ $# == 1 ]] || exit 2
if [[ "$1" =~ ^deploy-fixture\ ([a-f0-9]{64})\ (sha256:[a-f0-9]{64})$ ]]; then
    printf '%s %s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
else
    printf 'invalid release command\n' >&2
    exit 1
fi
