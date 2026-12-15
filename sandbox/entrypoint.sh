#!/bin/bash
# Private Mode sandbox entrypoint.
#
# Boots the sandbox in a fixed order, then drops the agent to an unprivileged
# uid. Nothing here talks to the network except the two self-checks below.
#
#   1. announce the posture
#   2. mount the encrypted vault  (/vault -> /vault-plain, gocryptfs)
#   3. start the mirror           (/workspace tmpfs -> vault, every few seconds)
#   4. drop to `agent` and exec the requested command
#
# Why /workspace is tmpfs: the agent's working tree lives in RAM only. The disk
# never sees plaintext; the only durable copy is the gocryptfs ciphertext in
# /vault. `scripts/killswitch.sh` mirrors one last time, unmounts the vault and
# stops the containers, so a stopped stack leaves nothing readable behind.
set -u

GATE_URL="${GATE_URL:-http://172.31.244.1:8080}"
REALM="${PM_REALM:-private-mode}"
PASSFILE="${PM_PASSFILE:-/run/pm/vault.pass}"
VAULT="${PM_VAULT:-/vault}"
# The plaintext mountpoint must live OUTSIDE the ciphertext directory, or
# gocryptfs refuses to initialise (cipherdir not empty) and a stray mirror would
# write plaintext into the ciphertext tree.
PLAIN="${PM_PLAIN:-/vault-plain}"
WORK="${PM_WORK:-/workspace}"
SYNC_INTERVAL="${PM_SYNC_INTERVAL:-5}"
AGENT_USER="${PM_AGENT_USER:-agent}"

log() { printf '[sandbox] %s\n' "$*" >&2; }

log "realm=${REALM} uid=$(id -u) gate=${GATE_URL}"

# ---------------------------------------------------------------- self-check
# Informational only: it proves the two properties the Gate relies on and never
# blocks startup.
if curl -fsS -m 4 -o /dev/null "${GATE_URL}/__pm/status"; then
  log "gate: reachable"
else
  log "gate: NOT reachable (agent will have no model access)"
fi

if curl -fsS -m 4 -o /dev/null https://example.com 2>/dev/null; then
  log "egress: DIRECT INTERNET REACHABLE — isolation is broken"
else
  log "egress: no direct route (expected)"
fi

if [ -n "${UPSTREAM_KEY:-}" ] || [ -n "${FIREWORKS_API_KEY:-}" ] || [ -n "${LITELLM_MASTER_KEY:-}" ]; then
  log "credential: PRESENT IN SANDBOX — this is a bug"
else
  log "credential: absent (expected; the Gate holds it)"
fi

# ------------------------------------------------------------ workspace prep
mkdir -p "${WORK}" "${PLAIN}"
chown -R "${AGENT_USER}:${AGENT_USER}" "${WORK}" 2>/dev/null || true

# ------------------------------------------------------------------- vault
vault_mounted() { mountpoint -q "${PLAIN}" 2>/dev/null; }

if [ ! -f "${PASSFILE}" ]; then
  log "vault: no passphrase at ${PASSFILE} — running WITHOUT encryption at rest"
elif [ ! -f "${VAULT}/gocryptfs.conf" ]; then
  log "vault: initialising new gocryptfs volume in ${VAULT}"
  if gocryptfs -q -nosyslog -init -passfile "${PASSFILE}" "${VAULT}"; then
    log "vault: initialised"
  else
    log "vault: init FAILED"
  fi
fi

if [ -f "${VAULT}/gocryptfs.conf" ] && ! vault_mounted; then
  # The plaintext mount is only visible inside this container. While it is
  # mounted it mirrors /workspace, so it exposes nothing the agent does not
  # already have; what it protects is data *at rest*, once unmounted.
  if gocryptfs -q -nosyslog -passfile "${PASSFILE}" "${VAULT}" "${PLAIN}"; then
    log "vault: mounted (ciphertext ${VAULT} -> plaintext ${PLAIN})"
  else
    log "vault: mount FAILED"
  fi
fi

# ------------------------------------------------------------- mirror loop
# Copies the tmpfs working tree into the encrypted vault. Guarded: it refuses
# to run unless the vault is actually mounted, so a sync can never write into a
# bare mountpoint and leave the two sides silently diverged.
sync_once() {
  vault_mounted || return 1
  command -v rsync >/dev/null 2>&1 || return 1
  rsync -a --delete --exclude '.git/objects/pack/*.tmp' "${WORK}/" "${PLAIN}/" 2>/dev/null
}

if [ -f "${VAULT}/gocryptfs.conf" ] && vault_mounted; then
  # seed the working tree from the vault on boot
  rsync -a "${PLAIN}/" "${WORK}/" 2>/dev/null || true
  chown -R "${AGENT_USER}:${AGENT_USER}" "${WORK}" 2>/dev/null || true
  log "workspace: seeded from vault"
fi

(
  while :; do
    sleep "${SYNC_INTERVAL}"
    sync_once || true
  done
) &
SYNC_PID=$!
log "mirror: every ${SYNC_INTERVAL}s (pid ${SYNC_PID})"

# Final mirror + unmount so a stop or kill switch leaves ciphertext only.
shutdown() {
  log "shutdown: final mirror"
  kill "${SYNC_PID}" 2>/dev/null || true
  sync_once && log "shutdown: mirrored"
  if vault_mounted; then
    # gocryptfs has no unmount flag; the mount is a FUSE mount.
    if fusermount3 -u "${PLAIN}" 2>/dev/null || umount "${PLAIN}" 2>/dev/null; then
      log "shutdown: vault sealed"
    else
      log "shutdown: vault unmount failed"
    fi
  fi
}
trap shutdown TERM INT

# --------------------------------------------------------------- drop + exec
if id "${AGENT_USER}" >/dev/null 2>&1; then
  exec gosu "${AGENT_USER}" "$@"
fi
log "no ${AGENT_USER} user; running as $(id -un)"
exec "$@"
