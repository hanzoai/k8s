#!/usr/bin/env bash
# Build rebranded Hanzo Kubernetes (hanzo-kube) binaries for linux/amd64 and linux/arm64.
#
# Upstream K3s source stays unmodified; rebranding is injected via Go -ldflags
# (pkg/version.Program=hanzo-kube, pkg/version.ProgramUpper=HANZO_KUBE).
#
# Usage:
#   hanzo/build.sh [--local | --buildx] [--push]
#
# Environment:
#   PROGRAM         Binary and distribution name (default: hanzo-kube)
#   PLATFORMS       BuildKit platforms (default: linux/amd64,linux/arm64)
#   REPO            OCI image repository (default: ghcr.io/hanzoai/kube)
#   TAG             Image tag (default: computed from git/k8s version)
#   GOOS / GOARCH   Target OS/arch for --local mode (default: linux/amd64)

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

PROGRAM="${PROGRAM:-hanzo-kube}"
PROGRAM_UPPER="${PROGRAM_UPPER:-$(printf '%s' "$PROGRAM" | tr '[:lower:]-' '[:upper:]_')}"
PLATFORMS="${PLATFORMS:-linux/amd64,linux/arm64}"
REPO="${REPO:-ghcr.io/hanzoai/kube}"
BUILD_MODE="${BUILD_MODE:-buildx}"
PUSH="${PUSH:-0}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --local) BUILD_MODE="local"; shift ;;
        --buildx) BUILD_MODE="buildx"; shift ;;
        --push) PUSH=1; shift ;;
        -h|--help)
            sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            printf '[hanzo-build] unknown argument: %s\n' "$1" >&2
            exit 1
            ;;
    esac
done

PKG="github.com/k3s-io/k3s"
COMMIT="$(git rev-parse --short=8 HEAD 2>/dev/null || printf 'unknown')"
GIT_TAG="${GIT_TAG:-$(git describe --tags --exact-match 2>/dev/null || true)}"
VERSION_K8S="$(go list -mod=readonly -m -f '{{if .Replace}}{{.Replace.Version}}{{else}}{{.Version}}{{end}}' k8s.io/kubernetes 2>/dev/null | sed 's/-k3s.*//' || printf 'v0.0.0')"
VERSION="${VERSION:-${GIT_TAG:-${VERSION_K8S}+hanzo-${COMMIT}}}"
TAG="${TAG:-$(printf '%s' "$VERSION" | tr '+' '-')}"

build_local() {
    local os="${GOOS:-linux}"
    local arch="${GOARCH:-$(go env GOARCH)}"
    local go_bin="${GO:-go}"

    export OS="$os"
    export ARCH="$arch"
    export GOOS="$os"
    export GOARCH="$arch"

    if [[ ! -d build/static ]]; then
        ./scripts/download
    fi

    # Build upstream multicall server + components first, then link rebranded binary.
    GO="$go_bin" ./scripts/build
    GO="$go_bin" ./scripts/package-cli

    local out_dir="dist/artifacts"
    local out_bin="${out_dir}/${PROGRAM}-${os}-${arch}"
    local ldflags="
        -X ${PKG}/pkg/version.Program=${PROGRAM}
        -X ${PKG}/pkg/version.ProgramUpper=${PROGRAM_UPPER}
        -X ${PKG}/pkg/version.Version=${VERSION}
        -X ${PKG}/pkg/version.GitCommit=${COMMIT}
        -w -s
    "
    mkdir -p "$out_dir"
    CGO_ENABLED=0 "$go_bin" build \
        -tags "urfave_cli_no_docs" \
        -buildvcs=false \
        -ldflags "${ldflags} -extldflags '-static'" \
        -o "$out_bin" \
        ./cmd/k3s

    (
        cd "$out_dir"
        sha256sum "$(basename "$out_bin")" >"$(basename "$out_bin").sha256"
    )
    printf '[hanzo-build] built %s (PROGRAM=%s VERSION=%s)\n' "$out_bin" "$PROGRAM" "$VERSION"
}

build_buildx() {
    local cmd=(
        docker buildx build
        --file hanzo/Dockerfile
        --platform "$PLATFORMS"
        --build-arg "PROGRAM=${PROGRAM}"
        --build-arg "PROGRAM_UPPER=${PROGRAM_UPPER}"
        --build-arg "COMMIT=${COMMIT}"
        --build-arg "VERSION=${VERSION}"
        --tag "${REPO}:${TAG}"
    )
    if [[ "$PUSH" == "1" ]]; then
        cmd+=(--push)
    else
        cmd+=(--output "type=local,dest=dist/hanzo-build")
    fi
    cmd+=(.)

    printf '[hanzo-build] running: %s\n' "${cmd[*]}"
    "${cmd[@]}"
}

case "$BUILD_MODE" in
    local) build_local ;;
    buildx) build_buildx ;;
    *)
        printf '[hanzo-build] unsupported BUILD_MODE=%s\n' "$BUILD_MODE" >&2
        exit 1
        ;;
esac
