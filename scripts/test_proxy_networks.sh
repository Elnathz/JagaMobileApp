#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/preflight.sh"

# Private releases must reject proxy exposure. Public releases accept only
# the existing edge network, and reject unknown networks in either mode.
jaga_check_api_networks private $'jaga-fixture_jaga_internal\njaga-fixture_jaga_egress'
if (jaga_check_api_networks private $'jaga-fixture_jaga_internal\npulih_edge' >/dev/null 2>&1); then
    echo 'ERROR: private fixture accepted proxy network' >&2
    exit 1
fi
jaga_check_api_networks public $'jaga-fixture_jaga_internal\njaga-fixture_jaga_egress\npulih_edge'
jaga_check_api_networks public-ready $'jaga-fixture_jaga_internal\npulih_edge'
if (jaga_check_api_networks public-ready 'jaga-fixture_jaga_internal' >/dev/null 2>&1); then
    echo 'ERROR: deployed public fixture is missing proxy network' >&2
    exit 1
fi
if (jaga_check_api_networks public $'jaga-fixture_jaga_internal\nunexpected' >/dev/null 2>&1); then
    echo 'ERROR: public fixture accepted unknown network' >&2
    exit 1
fi
echo 'PASS: fixture network isolation'
