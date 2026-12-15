#!/usr/bin/env bash
# Bring Private Mode down. With --lock, mirror and seal the vault first.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_DIR="${HOME}/.config/nexus-private-mode"
cd "${ROOT}"

if [[ "${1:-}" == "--lock" ]]; then
  exec "${ROOT}/scripts/killswitch.sh"
fi

# compose.yml declares these as required; supply them so `down` can interpolate.
if [[ -s "${ENV_DIR}/env" ]]; then set -a; . "${ENV_DIR}/env"; set +a; fi
export PM_VAULT_PASS="${ENV_DIR}/vault.pass"
: "${UPSTREAM_KEY:=unused-for-down}"

docker compose -f compose.yml down --remove-orphans
echo "private mode is down"
