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

cd "$(dirname "$0")/.."
export JAGA_IMAGE_REF=jaga-backend:test
export JAGA_TRUSTED_PROXY_IP=192.0.2.1
docker compose -f infra/docker-compose.prod.yml -f infra/proxy/docker-compose.pulih-edge.yml \
    config --no-env-resolution --format json | node -e '
const assert = require("node:assert/strict");
const { services } = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
assert(!Object.hasOwn(services.api.networks, "pulih_edge"), "Compose would register the generic API alias");
assert.deepEqual(Object.keys(services.db.networks), ["jaga_internal"]);
assert.equal(services.api.environment.TRUSTED_PROXY_IP, "192.0.2.1");
'
docker compose -f infra/proxy/docker-compose.web.yml config --format json | node -e '
const assert = require("node:assert/strict");
const { services } = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
assert.deepEqual(Object.keys(services), ["jaga-web"], "Compose would register a generic web alias");
assert(Object.hasOwn(services["jaga-web"].networks, "pulih_edge"));
'
echo 'PASS: Compose cannot register Pulih API or web aliases'
