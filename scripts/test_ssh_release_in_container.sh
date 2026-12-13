#!/usr/bin/env bash
set -euo pipefail
[[ -e /.dockerenv && ! -e /opt/jaga ]] || { echo 'requires a fresh isolated container' >&2; exit 1; }
mkdir -p /opt/jaga/scripts /opt/jaga/infra/env /usr/local/bin
cp /work/scripts/{ssh_release.sh,validate_ssh_release.sh} /opt/jaga/scripts/
printf 'test-host\n' > /opt/jaga/infra/env/automation-host
printf 'pulih-api\n' > /opt/jaga/infra/env/automation-pulih
cat > /opt/jaga/scripts/preflight.sh <<'SH'
jaga_die() { echo "$*" >&2; exit 1; }
jaga_private_file() { test -f "$1"; }
jaga_setup() { :; }
jaga_lock() { :; }
jaga_load_release() { JAGA_HOST_PORT=18081; }
jaga_verify_checkout() { :; }
jaga_verify_resources() { :; }
jaga_no_tooling() { :; }
jaga_pulih_snapshot() {
    local count=0
    [[ ! -f /tmp/pulih-count ]] || count="$(cat /tmp/pulih-count)"
    count=$((count + 1))
    printf '%s\n' "$count" > /tmp/pulih-count
    if [[ "${MOCK_PULIH_CHANGE:-}" == 1 && "$count" -ge 2 ]]; then
        echo changed
    else
        echo stable
    fi
}
jaga_capacity() { :; }
jaga_verify_image() { :; }
SH
cat > /opt/jaga/scripts/deploy.sh <<'SH'
#!/usr/bin/env bash
test "${JAGA_LOCK_INHERITED:-}" = 1
test "${JAGA_HTTPS_EXPOSURE:-0}" = "${EXPECT_HTTPS:-0}" || { echo 'ERROR: wrong HTTPS exposure mode' >&2; exit 1; }
touch /tmp/jaga-deploy-called
SH
cat > /usr/local/bin/git <<'SH'
#!/usr/bin/env bash
case "$1" in
  fetch|checkout) exit 0 ;;
  merge-base) [[ "${MOCK_ANCESTRY_FAIL:-}" != 1 ]] ;;
  rev-parse) printf '%s\n' "${EXPECTED_SHA}" ;;
  ls-remote) printf '%s\trefs/heads/main\n' "${EXPECTED_SHA}" ;;
  *) exit 1 ;;
esac
SH
cat > /usr/local/bin/docker <<'SH'
#!/usr/bin/env bash
[[ "$1" = pull ]]
SH
chmod +x /usr/local/bin/git /usr/local/bin/docker
export EXPECTED_SHA="$(printf '%064d' 1)"
digest="$(printf '%064d' 2)"
if SSH_ORIGINAL_COMMAND="deploy-fixture $EXPECTED_SHA sha256:$digest;id" bash /opt/jaga/scripts/ssh_release.sh >/dev/null 2>&1; then
    echo 'ERROR: shell injection accepted' >&2; exit 1
fi
if SSH_ORIGINAL_COMMAND="deploy-fixture $(printf '%064d' 3) sha256:$digest" bash /opt/jaga/scripts/ssh_release.sh >/dev/null 2>&1; then
    echo 'ERROR: stale SHA accepted' >&2; exit 1
fi
[[ ! -e /tmp/jaga-deploy-called ]]
rm -f /tmp/pulih-count
if MOCK_ANCESTRY_FAIL=1 SSH_ORIGINAL_COMMAND="deploy-fixture $EXPECTED_SHA sha256:$digest" bash /opt/jaga/scripts/ssh_release.sh >/dev/null 2>&1; then
    echo 'ERROR: unverified ancestry was accepted' >&2; exit 1
fi
[[ ! -e /tmp/jaga-deploy-called ]]
rm -f /tmp/pulih-count
if MOCK_PULIH_CHANGE=1 SSH_ORIGINAL_COMMAND="deploy-fixture $EXPECTED_SHA sha256:$digest" bash /opt/jaga/scripts/ssh_release.sh >/dev/null 2>&1; then
    echo 'ERROR: Pulih restart during preparation was accepted' >&2; exit 1
fi
[[ ! -e /tmp/jaga-deploy-called ]]
rm -f /tmp/pulih-count
SSH_ORIGINAL_COMMAND="deploy-fixture $EXPECTED_SHA sha256:$digest" bash /opt/jaga/scripts/ssh_release.sh
[[ -e /tmp/jaga-deploy-called ]]
grep -Fxq "JAGA_RELEASE_SHA=$EXPECTED_SHA" /opt/jaga/infra/env/release.env
grep -Fxq "JAGA_IMAGE_REF=ghcr.io/elnathz/jagamobileapp-backend@sha256:$digest" /opt/jaga/infra/env/release.env
printf '1\n' > /opt/jaga/infra/env/automation-https-exposure
rm -f /tmp/pulih-count
EXPECT_HTTPS=1 SSH_ORIGINAL_COMMAND="deploy-fixture $EXPECTED_SHA sha256:$digest" bash /opt/jaga/scripts/ssh_release.sh
printf 'unexpected\n' > /opt/jaga/infra/env/automation-https-exposure
if SSH_ORIGINAL_COMMAND="deploy-fixture $EXPECTED_SHA sha256:$digest" bash /opt/jaga/scripts/ssh_release.sh >/dev/null 2>&1; then
    echo 'ERROR: invalid HTTPS exposure setting accepted' >&2; exit 1
fi
echo 'PASS: restricted SSH dispatch rejects invalid and stale releases and deploys matching fixture'
