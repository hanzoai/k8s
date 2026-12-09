# Hanzo Kubernetes (`hanzoai/k8s`)

**Hanzo Kubernetes (`hanzo-kube`)** is Hanzo AI's downstream distribution of [CNCF K3s](https://github.com/k3s-io/k3s) (Apache-2.0), pre-configured for:

- **Hanzo microVMs (`hanzoai/vm`)** — single-node embedded SQLite clusters orchestrated by `hanzod` (`/v1/cluster`).
- **HA Edge & Bare-Metal Clusters** — multi-node control planes on Linux hosts (`van`, `evo`, `spark`) backed by native **`hanzoai/sql`** (PostgreSQL wire protocol / ZAP).

All Hanzo customization lives cleanly under [`hanzo/`](hanzo/) and [`hanzo.yml`](hanzo.yml) so upstream Kubernetes and K3s security releases merge without conflicts.

## Native Defaults Overlay

| File | Purpose |
| --- | --- |
| [`hanzo/config.yaml`](hanzo/config.yaml) | Disables `traefik` and `servicelb`, enforces `write-kubeconfig-mode: "0600"`, wires `oci.hanzo.ai` registry mirrors, and documents `https://hanzo.ai` OIDC and `hanzoai/sql` HA datastore flags. |
| [`hanzo/registries.yaml`](hanzo/registries.yaml) | Pre-configured containerd mirrors for `oci.hanzo.ai`, `ghcr.io`, and `docker.io`. |
| [`hanzo/manifests/hanzo-operator.yaml`](hanzo/manifests/hanzo-operator.yaml) | Auto-deployed `ghcr.io/hanzoai/operator` in `hanzo-operator-system` (pinned digest, least-privilege RBAC, `Recreate` rollout strategy for leader election). |
| [`hanzo/manifests/hanzo-ingress.yaml`](hanzo/manifests/hanzo-ingress.yaml) | Auto-deployed `ghcr.io/hanzoai/ingress` replacing Traefik as the default `IngressClass` (`ingress`). |
| [`hanzo/install.sh`](hanzo/install.sh) | Installs and launches `hanzo-kube` on bare-metal Linux (systemd) or inside `hanzoai/vm` microVMs (`--mode=microvm`). |
| [`hanzo/build.sh`](hanzo/build.sh) | Builds rebranded `hanzo-kube` (`PROGRAM=hanzo-kube`, `linux/amd64`, `linux/arm64`) via Go `-ldflags` or BuildKit (`hanzo/Dockerfile`). |
| [`hanzo.yml`](hanzo.yml) | Native Hanzo CI (`hanzo-build`) pipeline publishing `ghcr.io/hanzoai/k8s` multi-arch images. |

## Quick Start

### Bare-Metal / Edge Server (systemd)

```bash
# Single server (embedded SQLite)
sudo ./hanzo/install.sh --mode=baremetal --role=server

# HA control plane backed by hanzoai/sql (pass DSN via KMS-managed env file, never committed)
sudo HANZO_KUBE_DATASTORE_ENDPOINT="postgres://hanzo_kube:<secret>@sql.hanzo.internal:5432/hanzo_kube?sslmode=require" \
  ./hanzo/install.sh --mode=baremetal --role=server
```

### Hanzo microVM (`hanzoai/vm` + `hanzod /v1/cluster`)

```bash
./hanzo/install.sh --mode=microvm --role=server --bin=/usr/local/bin/hanzo-kube
```

## Building

```bash
# Multi-arch BuildKit image/artifacts (linux/amd64, linux/arm64)
./hanzo/build.sh

# Single-arch local Go build
GOOS=linux GOARCH=amd64 ./hanzo/build.sh --local
```

## Tracking Upstream K3s

Upstream `k3s-io/k3s` Go source is untouched by design:

```bash
git remote add upstream https://github.com/k3s-io/k3s.git 2>/dev/null || true
git fetch upstream
git merge upstream/main
```

## License & Attribution

Hanzo Kubernetes is a downstream distribution of [K3s](https://github.com/k3s-io/k3s), a [Cloud Native Computing Foundation (CNCF)](https://www.cncf.io/) project licensed under the [Apache License 2.0](LICENSE). Upstream copyright, licensing, and attribution are preserved in full.

## Hanzo HA & Quasar Consensus architecture

Bootstrap independent durable native Quasar coordination through Hanzo HA (`hanzoai/ha`, `github.com/luxfi/consensus/protocol/quasar`) before dependent Kubernetes services, retaining `hanzoai/kine` as the Kubernetes etcd-compatible adapter. Rendezvous hashing in `hanzoai/ha` proposes placement preferences only; Quasar/Kine coordination provides fenced writer ownership across cloud, network/ingress (`hanzoai/ingress`, retiring and absorbing `hanzo-ha-proxy`), data planes, and blockchain workloads. Existing SQL-backed deployments remain supported during migration; avoid circular dependencies. The live 3-node 2/3 CFT quorum profile is distinct from HIP-0125's 7-voter 5/7 BFT finality target. See [HIP-0125](https://github.com/hanzoai/hips/blob/main/HIPs/hip-0125-consensus-plugin-placement-platform.md). This is the target integration contract, not a claim of shipped implementation.
