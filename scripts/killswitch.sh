#!/usr/bin/env bash
# Kill switch: seal the vault, then stop the sandbox and the gate.
#
# Order matters. The vault is unmounted first so plaintext is gone from the page
# cache and the mountpoint before the processes that could touch it stop.
#
# Safe to call from the monitoring panel: it re-reads the host credential files
# itself, so it does not depend on the caller's environment.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_DIR="${HOME}/.config/nexus-private-mode"
cd "${ROOT}"

# compose.yml declares these as required; supply them so `down` can interpolate.
if [[ -s "${ENV_DIR}/env" ]]; then set -a; . "${ENV_DIR}/env"; set +a; fi
export PM_VAULT_PASS="${ENV_DIR}/vault.pass"
: "${UPSTREAM_KEY:=unused-for-down}"

echo "kill switch engaged at $(date -u +%FT%TZ)"

if docker ps --format '{{.Names}}' 2>/dev/null | grep -qx pm-agent; then
  if docker exec pm-agent sh -c 'mountpoint -q /vault-plain' 2>/dev/null; then
    # one last mirror, then unmount (gocryptfs mounts are FUSE mounts)
    docker exec pm-agent sh -c 'rsync -a --delete /workspace/ /vault-plain/ 2>/dev/null; fusermount3 -u /vault-plain || umount /vault-plain' 2>/dev/null \
      && echo "vault: mirrored and sealed" \
      || echo "vault: seal returned an error"
  else
    echo "vault: was not mounted"
  fi
else
  echo "sandbox: not running"
fi

docker compose -f compose.yml down --remove-orphans 2>&1 | tail -5
echo "private mode: down"
