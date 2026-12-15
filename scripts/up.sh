#!/usr/bin/env bash
# Bring Private Mode up: gate + sandbox.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${HOME}/.config/nexus-private-mode/env"
PASS_FILE="${HOME}/.config/nexus-private-mode/vault.pass"

cd "${ROOT}"

if [[ ! -s "${ENV_FILE}" ]]; then
  echo "provisioning the gate credential first..."
  "${ROOT}/scripts/provision-key.sh"
fi

# The vault passphrase never leaves the host except as a read-only mount that
# only the sandbox's root process can read. Generated once, 0600.
if [[ ! -s "${PASS_FILE}" ]]; then
  umask 077
  head -c 32 /dev/urandom | base64 | tr -d '\n' > "${PASS_FILE}"
  echo "generated vault passphrase: ${PASS_FILE} (0600, value not printed)"
fi
chmod 600 "${PASS_FILE}"

# shellcheck disable=SC1090
set -a; . "${ENV_FILE}"; set +a
export PM_VAULT_PASS="${PASS_FILE}"

mkdir -p state/vault state

docker compose -f compose.yml up -d --build

echo
echo "waiting for the gate..."
for _ in $(seq 1 40); do
  if curl -fsS -m 2 -o /dev/null http://172.31.244.1:8080/__pm/status 2>/dev/null; then
    echo "gate is up at http://172.31.244.1:8080"
    break
  fi
  sleep 1
done

echo
docker compose -f compose.yml ps
