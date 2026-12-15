#!/usr/bin/env bash
# Optional host hardening for the sandbox bridge.
#
# Docker's `internal: true` network stops the sandbox from reaching anything
# off-host, but the host itself is still on that link — and on this machine the
# only host port that answered from inside the sandbox was 22 (SSH). This script
# closes that: the sandbox may talk to the gate and to nothing else on the host.
#
#   ./scripts/harden-host.sh           apply
#   ./scripts/harden-host.sh --revert  remove the rules again
#   ./scripts/harden-host.sh --check   show current rules
#
# Needs root (sudo). Nothing else in the project requires sudo: this is an
# extra layer, not a dependency.
set -euo pipefail

SUBNET="${PM_SUBNET:-172.31.244.0/24}"
GATE_ADDR="${PM_GATE_ADDR:-172.31.244.1}"
GATE_PORT="${PM_GATE_PORT:-8080}"
CHAIN="PM-SANDBOX"

need_root() {
  [[ "${EUID}" -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }
}

case "${1:-apply}" in
  --check)
    need_root
    iptables -S "${CHAIN}" 2>/dev/null || echo "chain ${CHAIN} does not exist (not applied)"
    exit 0
    ;;
  --revert)
    need_root
    while iptables -C INPUT -j "${CHAIN}" 2>/dev/null; do iptables -D INPUT -j "${CHAIN}"; done
    iptables -F "${CHAIN}" 2>/dev/null || true
    iptables -X "${CHAIN}" 2>/dev/null || true
    echo "reverted: sandbox bridge rules removed"
    exit 0
    ;;
  apply) ;;
  *) echo "usage: $0 [apply|--revert|--check]" >&2; exit 2 ;;
esac

need_root

# Idempotent: rebuild the chain from scratch each time.
while iptables -C INPUT -j "${CHAIN}" 2>/dev/null; do iptables -D INPUT -j "${CHAIN}"; done
iptables -F "${CHAIN}" 2>/dev/null || true
iptables -X "${CHAIN}" 2>/dev/null || true
iptables -N "${CHAIN}"

# 1. the gate: the one thing the sandbox is allowed to reach
iptables -A "${CHAIN}" -s "${SUBNET}" -d "${GATE_ADDR}" -p tcp --dport "${GATE_PORT}" -j ACCEPT
# 2. established replies for that conversation
iptables -A "${CHAIN}" -s "${SUBNET}" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
# 3. everything else from the sandbox, to the host or through it, is dropped
iptables -A "${CHAIN}" -s "${SUBNET}" -j LOG --log-prefix "pm-sandbox-drop " --log-level 4 -m limit --limit 5/min
iptables -A "${CHAIN}" -s "${SUBNET}" -j DROP

iptables -I INPUT 1 -j "${CHAIN}"

echo "applied. sandbox ${SUBNET} may now reach ${GATE_ADDR}:${GATE_PORT} and nothing else on the host."
echo "verify from inside:  docker exec pm-agent curl -s -m 5 telnet://172.31.244.1:22  (should hang/fail)"
iptables -S "${CHAIN}"
