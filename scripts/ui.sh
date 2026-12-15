#!/usr/bin/env bash
# Start the monitoring panel on loopback.
#
# The panel holds no credential: it reads the Gate's read-only status endpoint,
# the sandbox's container state and the Gate's event log.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIND="${PM_UI_BIND:-127.0.0.1}"
PORT="${PM_UI_PORT:-7788}"

command -v node >/dev/null 2>&1 || { echo "node is required for the panel" >&2; exit 1; }

# Refuse to start on a port that something already answers on.
if curl -fsS -m 1 -o /dev/null "http://${BIND}:${PORT}/" 2>/dev/null; then
  echo "something is already serving http://${BIND}:${PORT}/ — pick PM_UI_PORT" >&2
  exit 1
fi

export PM_UI_BIND="${BIND}"
export PM_UI_PORT="${PORT}"
export PM_EVENTS_FILE="${PM_EVENTS_FILE:-${ROOT}/state/events.jsonl}"
export PM_GATE_STATUS="${PM_GATE_STATUS:-http://172.31.244.1:8080/__pm/status}"

echo "panel: http://${BIND}:${PORT}/"
exec node "${ROOT}/ui/server.js"
