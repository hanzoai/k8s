# syntax=docker/dockerfile:1.7
# Multi-arch BuildKit Dockerfile for Hanzo Kubernetes (hanzo-kube).
# Used by hanzo.yml (hanzo-build) and hanzo/build.sh for linux/amd64 and linux/arm64.

ARG GOLANG=golang:1.26.11-alpine3.24
ARG XX=tonistiigi/xx:1.6.1

FROM --platform=$BUILDPLATFORM ${XX} AS xx

FROM --platform=$BUILDPLATFORM ${GOLANG} AS builder
COPY --from=xx / /

ARG TARGETOS=linux
ARG TARGETARCH
ARG PROGRAM=hanzo-kube
ARG PROGRAM_UPPER=HANZO_KUBE
ARG COMMIT=dev
ARG VERSION=dev
ARG SELINUX=true

ENV TARGETOS=${TARGETOS}
ENV TARGETARCH=${TARGETARCH}
ENV SELINUX=${SELINUX}
ENV STATIC_BUILD=true
ENV SRC_DIR=/go/src/github.com/k3s-io/k3s
WORKDIR ${SRC_DIR}/

RUN apk -U add bash git file curl ca-certificates jq \
    tar zstd pigz alpine-sdk yq clang lld make coreutils \
    openssl-dev libffi-dev libuv-static \
    && if [ "${TARGETARCH}" = "arm64" ]; then apk -U add binutils-gold; fi \
    && xx-apk add gcc musl-dev linux-headers zlib-dev zlib-static \
       libseccomp libseccomp-dev libseccomp-static \
       sqlite-dev sqlite-static libselinux libselinux-dev \
       btrfs-progs-dev btrfs-progs-static

COPY ./scripts/ ./scripts/
COPY ./go.mod ./go.sum ./main.go ./
COPY ./manifests ./manifests
RUN mkdir -p bin dist
RUN --mount=type=cache,id=gomod,target=/go/pkg/mod \
    ./scripts/download

COPY ./cmd ./cmd
COPY ./pkg ./pkg
COPY ./contrib ./contrib
COPY ./hanzo ./hanzo

RUN --mount=type=cache,id=gomod,target=/go/pkg/mod \
    --mount=type=cache,id=gobuild-${TARGETOS}-${TARGETARCH},target=/root/.cache/go-build \
    GO=xx-go PROGRAM="${PROGRAM}" PROGRAM_UPPER="${PROGRAM_UPPER}" \
    GOOS="${TARGETOS}" GOARCH="${TARGETARCH}" \
    ./hanzo/build.sh --local

FROM alpine:3.24 AS runtime
ARG TARGETOS=linux
ARG TARGETARCH
ARG PROGRAM=hanzo-kube

RUN apk -U add ca-certificates iptables ip6tables tzdata conntrack-tools \
    && mkdir -p /etc/hanzo/kube /var/lib/hanzo/kube/server/manifests /usr/local/bin

COPY --from=builder /go/src/github.com/k3s-io/k3s/dist/artifacts/${PROGRAM}-${TARGETOS}-${TARGETARCH} /usr/local/bin/${PROGRAM}
COPY ./hanzo/config.yaml /etc/hanzo/kube/config.yaml
COPY ./hanzo/registries.yaml /etc/hanzo/kube/registries.yaml
COPY ./hanzo/manifests/ /var/lib/hanzo/kube/server/manifests/

RUN chmod 0755 /usr/local/bin/${PROGRAM} \
    && ln -s /usr/local/bin/${PROGRAM} /usr/local/bin/kubectl \
    && ln -s /usr/local/bin/${PROGRAM} /usr/local/bin/crictl \
    && ln -s /usr/local/bin/${PROGRAM} /usr/local/bin/ctr \
    && ln -s /usr/local/bin/${PROGRAM} /bin/k3s

VOLUME /var/lib/kubelet
VOLUME /var/lib/hanzo/kube
VOLUME /var/lib/cni
VOLUME /var/log

ENTRYPOINT ["/usr/local/bin/hanzo-kube"]
CMD ["server", "--config=/etc/hanzo/kube/config.yaml"]
