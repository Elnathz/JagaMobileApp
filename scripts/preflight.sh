#!/usr/bin/env bash
set -euo pipefail

jaga_die() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

jaga_setup() {
    local expected_host="$1" tool
    [[ -n "$expected_host" && "$(hostname)" == "$expected_host" ]] || jaga_die "host mismatch"
    cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
    [[ "$(pwd -P)" == /opt/jaga ]] || jaga_die "deployment directory must be /opt/jaga"

    for tool in awk cmp curl df docker flock git grep ss stat; do
        command -v "$tool" >/dev/null || jaga_die "missing tool: $tool"
    done

    export DOCKER_HOST=unix:///var/run/docker.sock JAGA_PROJECT=jaga-fixture COMPOSE_DISABLE_ENV_FILE=1
    unset DOCKER_CONTEXT DOCKER_TLS_VERIFY DOCKER_CERT_PATH COMPOSE_ENV_FILES COMPOSE_PROFILES
    docker version --format 'Docker Engine {{.Server.Version}}'
    docker compose version
    [[ "$(docker info --format '{{.OSType}}')" == linux ]] || jaga_die "local Linux Docker required"

    local env_file
    for env_file in infra/env/{db,migrate,api}.env; do
        jaga_private_file "$env_file"
    done
    grep -Eq '^DEMO_SEED_PASSWORD=[a-fA-F0-9]{64}$' infra/env/migrate.env ||
        jaga_die "DEMO_SEED_PASSWORD must be 32 bytes of random hex in migrate.env"
    local file
    for file in infra/env/{api,migrate}.env; do
        grep -Eq '^LEASE_SIGNING_KEY_ID=[[:xdigit:]]{8}(-[[:xdigit:]]{4}){3}-[[:xdigit:]]{12}$' "$file" &&
            grep -Eq '^LEASE_SIGNING_KEY_HEX=[a-fA-F0-9]{64}$' "$file" ||
            jaga_die "deployment signing key is missing or invalid in $file"
    done
    cmp -s <(grep '^LEASE_SIGNING_KEY_' infra/env/api.env | sort) \
        <(grep '^LEASE_SIGNING_KEY_' infra/env/migrate.env | sort) ||
        jaga_die "seed and API signing settings differ"
}

jaga_private_file() {
    local file="$1"
    [[ -f "$file" && ! -L "$file" && -s "$file" && "$(stat -c '%a:%u' -- "$file")" == "600:$EUID" ]] ||
        jaga_die "expected operator-owned mode-0600 file: $file"
}

jaga_load_release() {
    local release="$1" line key value
    jaga_private_file "$release"
    unset JAGA_IMAGE_REF JAGA_RELEASE_SHA JAGA_HOST_PORT
    while IFS= read -r line || [[ -n "$line" ]]; do
        case "$line" in
            ''|\#*) continue ;;
            JAGA_IMAGE_REF=*|JAGA_RELEASE_SHA=*|JAGA_HOST_PORT=*)
                key="${line%%=*}"
                value="${line#*=}"
                [[ ! -v "$key" ]] || jaga_die "duplicate release setting: $key"
                export "$key=$value"
                ;;
            *) jaga_die "unexpected release setting" ;;
        esac
    done < "$release"

    [[ "${JAGA_IMAGE_REF:-}" =~ ^ghcr\.io/elnathz/jagamobileapp-backend@sha256:[a-f0-9]{64}$ ]] ||
        jaga_die "expected approved GHCR repository and SHA-256 image digest"
    [[ "${JAGA_RELEASE_SHA:-}" =~ ^([a-f0-9]{40}|[a-f0-9]{64})$ ]] ||
        jaga_die "expected full Git commit SHA"
    export JAGA_HOST_PORT="${JAGA_HOST_PORT:-18081}"
    [[ "$JAGA_HOST_PORT" =~ ^[1-9][0-9]{3,4}$ ]] &&
        (( JAGA_HOST_PORT >= 1024 && JAGA_HOST_PORT <= 65535 )) ||
        jaga_die "invalid fixture host port"

    compose=(docker compose --project-name jaga-fixture --env-file "$release" -f infra/docker-compose.prod.yml)
    case "${JAGA_HTTPS_EXPOSURE:-0}" in
        0) ;;
        1)
            JAGA_TRUSTED_PROXY_IP="$(docker inspect --type container --format '{{range $name, $config := .NetworkSettings.Networks}}{{if eq $name "pulih_edge"}}{{$config.IPAddress}}{{end}}{{end}}' pulih-caddy-1)" ||
                jaga_die "cannot inspect Pulih Caddy proxy address"
            [[ "$JAGA_TRUSTED_PROXY_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
                jaga_die "Pulih Caddy has no IPv4 address on pulih_edge"
            export JAGA_TRUSTED_PROXY_IP
            compose+=(-f infra/proxy/docker-compose.pulih-edge.yml)
            ;;
        *) jaga_die "JAGA_HTTPS_EXPOSURE must be 0 or 1" ;;
    esac
    "${compose[@]}" config --quiet || jaga_die "private fixture Compose configuration is invalid"
}

jaga_verify_checkout() {
    local revision tracked_changes
    revision="$(git rev-parse HEAD)" || jaga_die "cannot verify release checkout"
    tracked_changes="$(git status --porcelain --untracked-files=no)" ||
        jaga_die "cannot check release checkout"
    [[ "$revision" == "$JAGA_RELEASE_SHA" && -z "$tracked_changes" ]] ||
        jaga_die "checkout must match the approved release SHA with clean tracked files"
}

jaga_pulih_snapshot() {
    local -a containers
    local container state url code
    read -r -a containers <<< "${PULIH_CONTAINERS:-}"
    (( ${#containers[@]} > 0 )) || jaga_die "set PULIH_CONTAINERS to the approved serving container names"
    for container in "${containers[@]}"; do
        [[ "$container" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || jaga_die "invalid Pulih container name"
        state="$(docker inspect --type container \
            --format '{{.Id}} {{.State.Status}} {{if index .State "Health"}}{{.State.Health.Status}}{{else}}none{{end}} {{.RestartCount}}' \
            "$container")" || jaga_die "cannot read Pulih container state"
        [[ "$state" =~ ^[a-f0-9]+[[:space:]]running[[:space:]](healthy|none)[[:space:]][0-9]+$ ]] ||
            jaga_die "Pulih serving container is unavailable or unhealthy: $container"
        printf '%s %s\n' "$container" "$state"
    done
    for url in "${PULIH_PRODUCTION_HEALTH_URL:-}" "${PULIH_STAGING_HEALTH_URL:-}"; do
        [[ -n "$url" ]] || continue
        [[ "$url" == https://* && "$url" != *@* ]] || jaga_die "Pulih health URLs must use HTTPS without user info"
        code="$(curl -q --noproxy '*' --silent --max-time 8 --output /dev/null --write-out '%{http_code}' -- "$url")" ||
            jaga_die "approved Pulih health request failed"
        [[ "$code" == 2?? ]] || jaga_die "approved Pulih health request returned HTTP $code"
        printf 'Pulih approved route HTTP %s\n' "$code"
    done
}

jaga_storage_capacity() {
    local path="$1" label="$2" disk inodes
    disk="$(df -Pk -- "$path" | awk 'NR==2 {print $4}')" || jaga_die "could not measure $label disk"
    inodes="$(df -Pi -- "$path" | awk 'NR==2 {print 100-$5}')" || jaga_die "could not measure $label inodes"
    [[ "$disk" =~ ^[0-9]+$ && "$inodes" =~ ^[0-9]+$ ]] ||
        jaga_die "could not measure $label storage"
    printf '%s disk available %s KiB, inodes available %s%%\n' "$label" "$disk" "$inodes"
    (( disk >= 10485760 && inodes > 0 )) || jaga_die "minimum $label disk or inode capacity is unavailable"
}

jaga_capacity() {
    local memory docker_root i cpu
    memory="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)"
    [[ "$memory" =~ ^[0-9]+$ ]] || jaga_die "could not measure RAM"
    printf 'Available RAM %s KiB\n' "$memory"
    (( memory >= 1572864 )) || jaga_die "minimum host RAM is unavailable"

    docker_root="$(docker info --format '{{.DockerRootDir}}')"
    [[ "$docker_root" == /* ]] || jaga_die "cannot resolve local Docker storage"
    jaga_storage_capacity . checkout
    jaga_storage_capacity "$docker_root" Docker

    local idle total next_idle next_total
    read -r idle total < <(jaga_cpu_ticks)
    for i in 1 2 3; do
        sleep 10
        read -r next_idle next_total < <(jaga_cpu_ticks)
        (( next_total > total && next_idle >= idle && next_idle - idle <= next_total - total )) ||
            jaga_die "could not measure host CPU"
        cpu=$(( 100 * (next_total - total - next_idle + idle) / (next_total - total) ))
        printf 'CPU over 10 seconds (%d/3): %d%%\n' "$i" "$cpu"
        (( cpu < 60 )) || jaga_die "host CPU reached 60 percent"
        idle="$next_idle"
        total="$next_total"
    done
}

jaga_cpu_ticks() {
    awk '/^cpu / {printf "%.0f %.0f\n", $5 + $6, $2 + $3 + $4 + $5 + $6 + $7 + $8 + $9}' /proc/stat
}

jaga_verify_db_settings() {
    local db_id="$1" expected_image observed postgres_command
    expected_image="$("${compose[@]}" config --images db)" ||
        jaga_die "cannot read the pinned fixture database image"
    observed="$(docker inspect --type container \
        --format '{{.Config.Image}}|{{.HostConfig.Memory}}|{{.HostConfig.NanoCpus}}|{{join .Config.Cmd " "}}' "$db_id")" ||
        jaga_die "cannot read the fixture database settings"
    postgres_command='postgres -c shared_buffers=128MB -c work_mem=4MB -c max_connections=20 -c maintenance_work_mem=64MB'
    [[ -n "$expected_image" && "$observed" == "$expected_image|671088640|500000000|$postgres_command" ]] ||
        jaga_die "fixture DB image or settings changed; use the separate database upgrade procedure"
}

jaga_check_api_networks() {
    local mode="$1" networks="$2" name found_internal=0 found_edge=0
    while IFS= read -r name; do
        case "$name" in
            jaga-fixture_jaga_internal) found_internal=1 ;;
            jaga-fixture_jaga_egress) ;;
            pulih_edge)
                [[ "$mode" == public || "$mode" == public-ready ]] || jaga_die "fixture API is attached to the Pulih edge"
                found_edge=1
                ;;
            '') ;;
            *) jaga_die "fixture API is attached to an unexpected network" ;;
        esac
    done <<< "$networks"
    (( found_internal )) || jaga_die "fixture API is missing its internal network"
    if [[ "$mode" == public-ready ]]; then
        (( found_edge )) || jaga_die "public fixture API is missing the Pulih edge"
    fi
}

jaga_connect_public_edge() {
    [[ "${JAGA_HTTPS_EXPOSURE:-0}" == 1 ]] || return 0
    local api_id networks names proxy_ip
    api_id="$("${compose[@]}" ps -q api)" || jaga_die "cannot resolve fixture API"
    [[ -n "$api_id" ]] || jaga_die "public fixture API is not running"
    networks="$(docker inspect --type container --format '{{range $name, $config := .NetworkSettings.Networks}}{{println $name}}{{end}}' "$api_id")"
    jaga_check_api_networks public "$networks"
    proxy_ip="$(docker inspect --type container --format '{{range $name, $config := .NetworkSettings.Networks}}{{if eq $name "pulih_edge"}}{{$config.IPAddress}}{{end}}{{end}}' pulih-caddy-1)" ||
        jaga_die "cannot recheck Pulih Caddy proxy address"
    [[ "$proxy_ip" == "$JAGA_TRUSTED_PROXY_IP" ]] || jaga_die "Pulih Caddy address changed during deployment"
    if ! grep -Fxq pulih_edge <<< "$networks"; then
        docker network connect --alias jaga-api pulih_edge "$api_id" ||
            jaga_die "cannot connect fixture API to the Pulih edge"
    fi
    names="$(docker inspect --type container --format '{{range (index .NetworkSettings.Networks "pulih_edge").DNSNames}}{{println .}}{{end}}' "$api_id")" ||
        jaga_die "cannot inspect fixture API aliases"
    grep -Fxq jaga-api <<< "$names" || jaga_die "fixture API is missing its proxy alias"
    if grep -Exq 'api|web' <<< "$names"; then
        docker network disconnect pulih_edge "$api_id" || jaga_die "cannot detach conflicting fixture API"
        jaga_die "fixture API used a DNS name reserved by Pulih"
    fi
}

jaga_verify_resources() {
    local db_id api_id listeners bindings name owner networks volumes resources resource
    db_id="$("${compose[@]}" ps -a -q db)" || jaga_die "cannot resolve fixture database"
    if [[ -n "$db_id" ]]; then
        jaga_verify_db_settings "$db_id"
        bindings="$(docker inspect --type container --format '{{len .HostConfig.PortBindings}}' "$db_id")"
        [[ "$bindings" == 0 ]] || jaga_die "existing fixture database publishes a host port"
        name="$(docker inspect --type container \
            --format '{{range .Mounts}}{{if eq .Destination "/var/lib/postgresql/data"}}{{.Name}}{{end}}{{end}}' "$db_id")"
        [[ "$name" == jaga-fixture_postgres_data ]] ||
            jaga_die "existing fixture database mount differs from the approved volume"
        networks="$(docker inspect --type container --format '{{range $name, $config := .NetworkSettings.Networks}}{{println $name}}{{end}}' "$db_id")"
        [[ "$networks" == jaga-fixture_jaga_internal ]] || jaga_die "fixture DB must use only its internal network"
    fi
    api_id="$("${compose[@]}" ps -q api)" || jaga_die "cannot resolve fixture API"
    listeners="$(ss -H -ltn "sport = :$JAGA_HOST_PORT")" || jaga_die "could not check fixture port"
    if [[ -n "$api_id" ]]; then
        bindings="$(docker port "$api_id" 18081/tcp)" ||
            jaga_die "existing fixture API has no expected port binding"
        [[ "$bindings" == "127.0.0.1:$JAGA_HOST_PORT" ]] ||
            jaga_die "existing fixture API binding differs from the release"
        networks="$(docker inspect --type container --format '{{range $name, $config := .NetworkSettings.Networks}}{{println $name}}{{end}}' "$api_id")"
        if [[ "${JAGA_HTTPS_EXPOSURE:-0}" == 1 ]]; then
            jaga_check_api_networks public "$networks"
        else
            jaga_check_api_networks private "$networks"
        fi
    fi
    if [[ -n "$listeners" ]]; then
        [[ -n "$api_id" ]] || jaga_die "fixture host port is already in use"
        awk -v bind="127.0.0.1:$JAGA_HOST_PORT" '$4 != bind { exit 1 }' <<< "$listeners" ||
            jaga_die "a non-fixture address is listening on the fixture port"
    fi

    networks="$(docker network ls --format '{{.Name}}')"
    resources="$("${compose[@]}" config --networks)"
    for resource in $resources; do
        name="jaga-fixture_$resource"
        if grep -Fxq "$name" <<< "$networks"; then
            owner="$(docker network inspect --format '{{index .Labels "com.docker.compose.project"}}' "$name")"
            [[ "$owner" == jaga-fixture ]] || jaga_die "fixture network name is already owned elsewhere"
        fi
    done
    volumes="$(docker volume ls --format '{{.Name}}')"
    resources="$("${compose[@]}" config --volumes)"
    for resource in $resources; do
        name="jaga-fixture_$resource"
        if grep -Fxq "$name" <<< "$volumes"; then
            owner="$(docker volume inspect --format '{{index .Labels "com.docker.compose.project"}}' "$name")"
            [[ "$owner" == jaga-fixture ]] || jaga_die "fixture volume name is already owned elsewhere"
        fi
    done
}

jaga_lock() {
    umask 077
    state_dir=infra/env/.jaga-state
    mkdir -p -- "$state_dir"
    [[ ! -L "$state_dir" && "$(stat -c '%a:%u' -- "$state_dir")" == "700:$EUID" ]] ||
        jaga_die "deployment state must be owned by this operator and have mode 0700"
    if [[ "${JAGA_LOCK_INHERITED:-}" == 1 ]]; then
        [[ -e /proc/$$/fd/9 && -f "$state_dir/deploy.lock" && ! -L "$state_dir/deploy.lock" ]] ||
            jaga_die "inherited deployment lock is missing"
        [[ "$(stat -Lc '%d:%i' /proc/$$/fd/9)" == "$(stat -c '%d:%i' "$state_dir/deploy.lock")" ]] ||
            jaga_die "inherited deployment lock does not match"
    else
        exec 9>>"$state_dir/deploy.lock"
    fi
    flock -n 9 || jaga_die "another JAGA release or rollback is running"
}

jaga_no_tooling() {
    local service running
    for service in migrate seed; do
        running="$(docker ps -q --filter 'label=com.docker.compose.project=jaga-fixture' \
            --filter "label=com.docker.compose.service=$service")"
        [[ -z "$running" ]] || jaga_die "fixture $service is already running"
    done
}

jaga_verify_image() {
    local revision
    revision="$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$JAGA_IMAGE_REF")"
    [[ "$revision" == "$JAGA_RELEASE_SHA" ]] ||
        jaga_die "image revision does not match the approved Git SHA"
}

jaga_smoke() {
    local api="http://127.0.0.1:$JAGA_HOST_PORT" readiness catalog
    local -a get=(curl -q --noproxy '*' --fail --silent --show-error --max-time 8)
    "${get[@]}" "$api/health" >/dev/null
    readiness="$("${get[@]}" "$api/ready")"
    grep -Eq '"status"[[:space:]]*:[[:space:]]*"ready"' <<< "$readiness" &&
        grep -Eq '"mode"[[:space:]]*:[[:space:]]*"fixture"' <<< "$readiness" &&
        grep -Eq '"live_gate_ready"[[:space:]]*:[[:space:]]*false' <<< "$readiness" ||
        jaga_die "API readiness did not confirm fixture mode"
    catalog="$("${get[@]}" "$api/api/v1/public/volcanoes")"
    grep -Eq '"data"[[:space:]]*:[[:space:]]*\[[[:space:]]*\{' <<< "$catalog" &&
        grep -Eq '"mode"[[:space:]]*:[[:space:]]*"fixture"' <<< "$catalog" ||
        jaga_die "fixture volcano catalog is empty or in another mode"
    printf 'JAGA /health, /ready (fixture), and seeded volcano catalog passed\n'
}

jaga_write_release() {
    printf 'JAGA_IMAGE_REF=%s\nJAGA_RELEASE_SHA=%s\nJAGA_HOST_PORT=%s\n' \
        "$JAGA_IMAGE_REF" "$JAGA_RELEASE_SHA" "$JAGA_HOST_PORT" > "$1"
}

jaga_record_release() {
    local action="$1" tmp
    if [[ -e "$state_dir/current.env" ]]; then
        jaga_private_file "$state_dir/current.env"
    fi
    tmp="$(mktemp "$state_dir/.current.XXXXXXXX")"
    jaga_write_release "$tmp"
    if [[ -f "$state_dir/current.env" ]] && ! cmp -s "$tmp" "$state_dir/current.env"; then
        cp -- "$state_dir/current.env" "$state_dir/.previous.env"
        mv -f -- "$state_dir/.previous.env" "$state_dir/previous.env"
    fi
    mv -f -- "$tmp" "$state_dir/current.env"
    printf '%s %s project=jaga-fixture sha=%s image=%s checks=fixture-smoke,pulih-baseline\n' \
        "$(date -u +%FT%TZ)" "$action" "$JAGA_RELEASE_SHA" "$JAGA_IMAGE_REF" |
        tee -a "$state_dir/releases.log"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    [[ "$#" -eq 1 ]] || jaga_die "usage: bash scripts/preflight.sh EXPECTED_HOSTNAME"
    jaga_setup "$1"
    jaga_load_release infra/env/release.env
    jaga_verify_checkout
    jaga_verify_resources
    jaga_no_tooling
    jaga_pulih_snapshot >/dev/null
    jaga_capacity
    printf 'Preflight passed for jaga-fixture (%s on 127.0.0.1:%s)\n' "$JAGA_IMAGE_REF" "$JAGA_HOST_PORT"
fi
