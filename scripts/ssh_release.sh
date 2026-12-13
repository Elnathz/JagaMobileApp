#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
cd /opt/jaga
source scripts/preflight.sh

read -r release_sha release_digest < <(bash scripts/validate_ssh_release.sh "${SSH_ORIGINAL_COMMAND:-}")
[[ "$release_sha" =~ ^[a-f0-9]{64}$ && "$release_digest" =~ ^sha256:[a-f0-9]{64}$ ]] ||
    jaga_die "invalid release command"
jaga_private_file infra/env/automation-host
jaga_private_file infra/env/automation-pulih
IFS= read -r expected_host < infra/env/automation-host
IFS= read -r PULIH_CONTAINERS < infra/env/automation-pulih
export PULIH_CONTAINERS
[[ "$expected_host" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ]] || jaga_die "invalid automation host"
unset JAGA_HTTPS_EXPOSURE JAGA_TRUSTED_PROXY_IP
if [[ -e infra/env/automation-https-exposure ]]; then
    jaga_private_file infra/env/automation-https-exposure
    [[ "$(cat infra/env/automation-https-exposure)" == 1 ]] ||
        jaga_die "invalid automation HTTPS exposure setting"
    export JAGA_HTTPS_EXPOSURE=1
fi
jaga_setup "$expected_host"
jaga_lock
jaga_load_release infra/env/release.env
jaga_verify_checkout
jaga_verify_resources
jaga_no_tooling
pulih_before="$(jaga_pulih_snapshot)"
jaga_capacity

old_sha="$(git rev-parse HEAD)"
git fetch --deepen=200 origin main
[[ "$(git rev-parse FETCH_HEAD)" == "$release_sha" ]] || jaga_die "release is not current main"
git merge-base --is-ancestor "$old_sha" "$release_sha" || jaga_die "release is not a descendant of the current checkout"
new_image="ghcr.io/elnathz/jagamobileapp-backend@$release_digest"
docker pull "$new_image"
JAGA_IMAGE_REF="$new_image" JAGA_RELEASE_SHA="$release_sha" jaga_verify_image
[[ "$(git ls-remote origin refs/heads/main | cut -f1)" == "$release_sha" ]] ||
    jaga_die "main changed while preparing the release"
[[ "$(jaga_pulih_snapshot)" == "$pulih_before" ]] ||
    jaga_die "Pulih serving state changed during release preparation"

git checkout --detach "$release_sha"
umask 077
manifest="$(mktemp infra/env/.release.XXXXXXXX)"
printf 'JAGA_IMAGE_REF=%s\nJAGA_RELEASE_SHA=%s\nJAGA_HOST_PORT=%s\n' \
    "$new_image" "$release_sha" "$JAGA_HOST_PORT" > "$manifest"
mv -f -- "$manifest" infra/env/release.env
export JAGA_LOCK_INHERITED=1
bash scripts/deploy.sh "$expected_host"
[[ "$(jaga_pulih_snapshot)" == "$pulih_before" ]] ||
    jaga_die "Pulih serving state changed during automated release"
