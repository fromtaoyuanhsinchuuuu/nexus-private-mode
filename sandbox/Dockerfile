# Private Mode sandbox — the untrusted side.
#
# Contains the coding agent and its toolchain, and nothing that can reach the
# network on its own: the container is attached only to an internal Docker
# network, so the Gate is the single exit. No credential is baked in; the
# agent's configured API key is a dummy the Gate overwrites.
FROM node:22-bookworm-slim

ARG GOCRYPTFS_VERSION=2.7.0
# TARGETARCH is supplied by BuildKit (amd64, arm64, ...). Do not default it:
# a default here would override the platform and pull the wrong gocryptfs build.
ARG TARGETARCH

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl git jq less procps ripgrep fuse3 tini \
      rsync gosu mount \
      python3 python3-pytest make \
 && rm -rf /var/lib/apt/lists/*

# gocryptfs: encryption at rest for the workspace vault (static build, so the
# image needs no C toolchain and only /dev/fuse at runtime).
RUN set -eux; \
    url="https://github.com/rfjakob/gocryptfs/releases/download/v${GOCRYPTFS_VERSION}/gocryptfs_v${GOCRYPTFS_VERSION}_linux-static_${TARGETARCH}.tar.gz"; \
    curl -fsSL "$url" -o /tmp/gocryptfs.tgz; \
    tar -xzf /tmp/gocryptfs.tgz -C /usr/local/bin gocryptfs gocryptfs-xray; \
    chmod 0755 /usr/local/bin/gocryptfs /usr/local/bin/gocryptfs-xray; \
    rm /tmp/gocryptfs.tgz; \
    gocryptfs -version

# The coding agent. Pinned release tarball, not the install script: the script
# is interactive (it opens a device-auth flow), which cannot run in a build.
# glibc build, since this image is Debian.
ARG OPENCODE_VERSION=2.5.1
RUN set -eux; \
    url="https://github.com/anomalyco/opencode/releases/download/v${OPENCODE_VERSION}/opencode-linux-${TARGETARCH}.tar.gz"; \
    curl -fsSL "$url" -o /tmp/opencode.tgz; \
    tar -xzf /tmp/opencode.tgz -C /usr/local/bin opencode; \
    chmod 0755 /usr/local/bin/opencode; \
    rm /tmp/opencode.tgz; \
    opencode --version

# node:22-slim already owns uid 1000 as `node`; repurpose it so the agent's uid
# matches the host user that owns the mounted workspace.
RUN groupmod -n agent node \
 && usermod -l agent -d /home/agent -m node \
 && chown -R agent:agent /home/agent

COPY entrypoint.sh /usr/local/bin/pm-entrypoint
RUN chmod 0755 /usr/local/bin/pm-entrypoint

# The agent's client config: it points at the gate and carries a dummy key.
COPY --chown=agent:agent opencode.json /home/agent/.config/opencode/opencode.json

# The entrypoint starts as root so it can mount the gocryptfs vault in this
# container's namespace, then drops to `agent` with gosu before exec'ing the
# requested command. The agent process itself never runs as root.
WORKDIR /workspace
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/pm-entrypoint"]
CMD ["sleep", "infinity"]
