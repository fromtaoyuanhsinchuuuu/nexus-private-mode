#!/usr/bin/env bash
# Provision the Gate's credential, once.
#
# Private Mode keeps exactly one copy of the inference credential, on the host,
# in a 0600 file that only the Gate reads. It is never written into the sandbox
# image, the compose file, the event log or the UI.
#
# Source of the credential: the inference gateway this machine already runs
# (LiteLLM at 127.0.0.1:4000, which routes `fireworks-nexus-auto`). Adjust
# PM_KEY_SOURCE if you point Private Mode at a different gateway.
set -euo pipefail

ENV_DIR="${HOME}/.config/nexus-private-mode"
ENV_FILE="${ENV_DIR}/env"
CONTAINER="${PM_KEY_SOURCE_CONTAINER:-litellm-litellm-1}"
VAR="${PM_KEY_SOURCE_VAR:-LITELLM_MASTER_KEY}"

umask 077
mkdir -p "${ENV_DIR}"
chmod 700 "${ENV_DIR}"

if [[ -s "${ENV_FILE}" ]] && grep -q '^UPSTREAM_KEY=' "${ENV_FILE}"; then
  echo "credential already provisioned: ${ENV_FILE}"
  exit 0
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "docker is required to read the gateway credential" >&2
  exit 1
fi

key="$(docker inspect "${CONTAINER}" \
        --format '{{range .Config.Env}}{{println .}}{{end}}' 2>/dev/null \
      | sed -n "s/^${VAR}=//p" | head -n1)"

if [[ -z "${key}" ]]; then
  cat >&2 <<EOF
could not read ${VAR} from container ${CONTAINER}.

Set it yourself instead:

  install -m 600 /dev/null ${ENV_FILE}
  printf 'UPSTREAM_KEY=%s\n' '<your-inference-key>' > ${ENV_FILE}
EOF
  exit 1
fi

printf 'UPSTREAM_KEY=%s\n' "${key}" > "${ENV_FILE}"
chmod 600 "${ENV_FILE}"
unset key

echo "credential stored in ${ENV_FILE} (0600, value not printed)"
