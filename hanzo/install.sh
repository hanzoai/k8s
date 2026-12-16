#!/usr/bin/env bash
# Hanzo Kubernetes (hanzo-kube) installer and runtime launcher.
#
# Supports:
#   - Bare-metal Linux clusters (systemd hosts such as spark / halo)
#   - Hanzo microVMs (hanzoai/vm + hanzod /v1/cluster, embedded SQLite, no systemd required)
#
# Usage:
#   hanzo/install.sh [options] [-- <extra hanzo-kube args>]
#
# Options:
#   --mode=auto|baremetal|microvm   Target runtime mode (default: auto)
#   --role=server|agent             Node role (default: server)
#   --version=<tag>                 Release tag to download from github.com/hanzoai/k8s
#   --bin=<path>                    Use an existing local hanzo-kube binary instead of downloading
#   --data-dir=<path>               Data directory (default: /var/lib/hanzo/kube)
#   --config-dir=<path>             Config directory (default: /etc/hanzo/kube)
#   --kubeconfig=<path>             Admin kubeconfig path (default: <config-dir>/kubeconfig.yaml)
#   --datastore-endpoint=<dsn>      External hanzoai/sql DSN (or set HANZO_KUBE_DATASTORE_ENDPOINT)
#   --server=<url>                  Control-plane URL for agents or joining HA servers
#   --token-file=<path>             Cluster join token file (mode 0600)
#   --no-start                      Install binary, config, and manifests without starting
#   -h, --help                      Show this help text

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

PROGRAM="${PROGRAM:-hanzo-kube}"
MODE="${HANZO_KUBE_MODE:-auto}"
ROLE="${HANZO_KUBE_ROLE:-server}"
VERSION="${HANZO_KUBE_VERSION:-latest}"
LOCAL_BIN="${HANZO_KUBE_BIN:-}"
BIN_DIR="${HANZO_KUBE_BIN_DIR:-/usr/local/bin}"
CONFIG_DIR="${HANZO_KUBE_CONFIG_DIR:-/etc/hanzo/kube}"
DATA_DIR="${HANZO_KUBE_DATA_DIR:-/var/lib/hanzo/kube}"
KUBECONFIG_PATH="${HANZO_KUBE_KUBECONFIG:-}"
DATASTORE_ENDPOINT="${HANZO_KUBE_DATASTORE_ENDPOINT:-}"
SERVER_URL="${HANZO_KUBE_URL:-}"
TOKEN_FILE="${HANZO_KUBE_TOKEN_FILE:-}"
NO_START=0
EXTRA_ARGS=()

usage() {
    sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'
}

log() {
    printf '[hanzo-kube] %s\n' "$*" >&2
}

die() {
    printf '[hanzo-kube] ERROR: %s\n' "$*" >&2
    exit 1
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --mode=*) MODE="${1#*=}"; shift ;;
        --role=*) ROLE="${1#*=}"; shift ;;
        --version=*) VERSION="${1#*=}"; shift ;;
        --bin=*) LOCAL_BIN="${1#*=}"; shift ;;
        --data-dir=*) DATA_DIR="${1#*=}"; shift ;;
        --config-dir=*) CONFIG_DIR="${1#*=}"; shift ;;
        --kubeconfig=*) KUBECONFIG_PATH="${1#*=}"; shift ;;
        --datastore-endpoint=*) DATASTORE_ENDPOINT="${1#*=}"; shift ;;
        --server=*) SERVER_URL="${1#*=}"; shift ;;
        --token-file=*) TOKEN_FILE="${1#*=}"; shift ;;
        --no-start) NO_START=1; shift ;;
        -h|--help) usage; exit 0 ;;
        --) shift; EXTRA_ARGS+=("$@"); break ;;
        *) EXTRA_ARGS+=("$1"); shift ;;
    esac
done

detect_arch() {
    local arch
    arch="$(uname -m)"
    case "$arch" in
        x86_64|amd64) printf 'amd64' ;;
        aarch64|arm64) printf 'arm64' ;;
        *) die "unsupported architecture: ${arch}" ;;
    esac
}

detect_mode() {
    if [[ "$MODE" != "auto" ]]; then
        printf '%s' "$MODE"
        return
    fi
    # Inside hanzoai/vm microVMs (managed by hanzod /v1/cluster), PID 1 is not systemd
    # or HANZOD_CLUSTER_SOCKET / /run/hanzod is present.
    if [[ -n "${HANZOD_CLUSTER_SOCKET:-}" || -d /run/hanzod || ! -d /run/systemd/system ]]; then
        printf 'microvm'
    else
        printf 'baremetal'
    fi
}

install_binary() {
    local arch target tmp
    arch="$(detect_arch)"
    target="${BIN_DIR}/${PROGRAM}"
    mkdir -p "$BIN_DIR"

    if [[ -n "$LOCAL_BIN" ]]; then
        [[ -f "$LOCAL_BIN" ]] || die "local binary not found: ${LOCAL_BIN}"
        install -m 0755 "$LOCAL_BIN" "$target"
    elif [[ -x "$target" && "$VERSION" == "existing" ]]; then
        log "keeping existing binary at ${target}"
    else
        local url
        if [[ "$VERSION" == "latest" ]]; then
            url="https://github.com/hanzoai/k8s/releases/latest/download/${PROGRAM}-linux-${arch}"
        else
            url="https://github.com/hanzoai/k8s/releases/download/${VERSION}/${PROGRAM}-linux-${arch}"
        fi
        tmp="$(mktemp)"
        trap 'rm -f "$tmp"' RETURN
        log "downloading ${url}"
        curl -fsSL --retry 3 --output "$tmp" "$url" || die "failed to download ${url} (pass --bin=/path/to/${PROGRAM} for local builds)"
        install -m 0755 "$tmp" "$target"
    fi

    for link in kubectl crictl ctr; do
        if [[ ! -e "${BIN_DIR}/${link}" ]]; then
            ln -s "$target" "${BIN_DIR}/${link}"
        fi
    done
    log "installed ${target} (arch=${arch})"
}

stage_overlay() {
    local manifest_dir="${DATA_DIR}/server/manifests"
    mkdir -p "$CONFIG_DIR" "$DATA_DIR" "$manifest_dir"
    chmod 0700 "$CONFIG_DIR"

    if [[ ! -f "${CONFIG_DIR}/config.yaml" ]]; then
        install -m 0644 "${SCRIPT_DIR}/config.yaml" "${CONFIG_DIR}/config.yaml"
    else
        log "preserving existing ${CONFIG_DIR}/config.yaml"
    fi

    if [[ ! -f "${CONFIG_DIR}/registries.yaml" ]]; then
        install -m 0644 "${SCRIPT_DIR}/registries.yaml" "${CONFIG_DIR}/registries.yaml"
    else
        log "preserving existing ${CONFIG_DIR}/registries.yaml"
    fi

    if [[ "$ROLE" == "server" && -d "${SCRIPT_DIR}/manifests" ]]; then
        local required_manifest
        for required_manifest in hanzo-iam-rbac.yaml hanzo-ingress.yaml hanzo-operator.yaml; do
            [[ -f "${SCRIPT_DIR}/manifests/${required_manifest}" ]] || die "missing bootstrap manifest: ${SCRIPT_DIR}/manifests/${required_manifest}"
        done
        for f in "${SCRIPT_DIR}/manifests"/*.yaml; do
            [[ -f "$f" ]] || continue
            install -m 0644 "$f" "${manifest_dir}/$(basename "$f")"
        done
        log "staged auto-deploy manifests (including hanzo-iam-rbac.yaml) into ${manifest_dir}"
    fi
}

build_runtime_args() {
    RUNTIME_ARGS=(
        "$ROLE"
        "--config=${CONFIG_DIR}/config.yaml"
        "--data-dir=${DATA_DIR}"
        "--private-registry=${CONFIG_DIR}/registries.yaml"
    )
    if [[ "$ROLE" == "server" ]]; then
        RUNTIME_ARGS+=(
            "--write-kubeconfig=${KUBECONFIG_PATH}"
            "--write-kubeconfig-mode=0600"
        )
        if [[ -n "$DATASTORE_ENDPOINT" ]]; then
            RUNTIME_ARGS+=("--datastore-endpoint=${DATASTORE_ENDPOINT}")
        fi
    fi
    if [[ -n "$SERVER_URL" ]]; then
        RUNTIME_ARGS+=("--server=${SERVER_URL}")
    fi
    if [[ -n "$TOKEN_FILE" ]]; then
        RUNTIME_ARGS+=("--token-file=${TOKEN_FILE}")
    fi
    if [[ ${#EXTRA_ARGS[@]} -gt 0 ]]; then
        RUNTIME_ARGS+=("${EXTRA_ARGS[@]}")
    fi
}

install_systemd_unit() {
    local unit_name="${PROGRAM}.service"
    local unit_path="/etc/systemd/system/${unit_name}"
    local env_file="${CONFIG_DIR}/${PROGRAM}.env"

    if [[ ! -f "$env_file" ]]; then
        install -m 0600 /dev/null "$env_file"
    fi

    local exec_args=""
    local arg
    for arg in "${RUNTIME_ARGS[@]}"; do
        # Never embed raw datastore credentials in systemd unit files; use EnvironmentFile.
        if [[ "$arg" == --datastore-endpoint=* ]]; then
            continue
        fi
        exec_args+=" $(printf '%q' "$arg")"
    done

    cat >"$unit_path" <<EOF
[Unit]
Description=Hanzo Kubernetes (${ROLE})
Documentation=https://github.com/hanzoai/k8s
Wants=network-online.target
After=network-online.target

[Service]
Type=notify
EnvironmentFile=-${env_file}
KillMode=process
Delegate=yes
LimitNOFILE=1048576
LimitNPROC=infinity
LimitCORE=infinity
TasksMax=infinity
TimeoutStartSec=0
Restart=always
RestartSec=5s
ExecStartPre=-/sbin/modprobe br_netfilter
ExecStartPre=-/sbin/modprobe overlay
ExecStart=${BIN_DIR}/${PROGRAM}${exec_args}

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable "$unit_name"
    if [[ "$NO_START" -eq 0 ]]; then
        systemctl restart "$unit_name"
        log "started ${unit_name}"
    else
        log "installed ${unit_name} (--no-start)"
    fi
}

run_microvm() {
    # MicroVM mode for hanzoai/vm + hanzod (/v1/cluster).
    # Uses embedded SQLite by default and writes kubeconfig to ${KUBECONFIG_PATH} (/etc/hanzo/kube/kubeconfig.yaml).
    if [[ "$NO_START" -eq 1 ]]; then
        log "staged microvm configuration under ${CONFIG_DIR} and ${DATA_DIR} (--no-start)"
        return 0
    fi
    log "launching ${PROGRAM} in microvm mode (role=${ROLE}, data-dir=${DATA_DIR}, kubeconfig=${KUBECONFIG_PATH})"
    exec "${BIN_DIR}/${PROGRAM}" "${RUNTIME_ARGS[@]}"
}

main() {
    [[ "$(uname -s)" == "Linux" ]] || die "hanzo-kube requires Linux (detected: $(uname -s))"
    [[ "$ROLE" == "server" || "$ROLE" == "agent" ]] || die "invalid --role=${ROLE} (expected server or agent)"
    if [[ -z "$KUBECONFIG_PATH" ]]; then
        KUBECONFIG_PATH="${CONFIG_DIR}/kubeconfig.yaml"
    fi

    local resolved_mode
    resolved_mode="$(detect_mode)"
    log "mode=${resolved_mode} role=${ROLE} config-dir=${CONFIG_DIR} data-dir=${DATA_DIR}"

    install_binary
    stage_overlay
    build_runtime_args

    case "$resolved_mode" in
        baremetal) install_systemd_unit ;;
        microvm) run_microvm ;;
        *) die "invalid --mode=${resolved_mode} (expected auto, baremetal, or microvm)" ;;
    esac
}

main "$@"
