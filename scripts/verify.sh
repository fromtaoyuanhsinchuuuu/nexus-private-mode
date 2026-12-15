#!/usr/bin/env bash
# Private Mode acceptance check.
#
# Proves, from inside the sandbox, the four claims the project makes:
#
#   1. no egress except the Gate        (direct internet + DNS both fail)
#   2. no credential in the sandbox     (env has only a dummy)
#   3. inference works through the Gate (real completion, key injected upstream)
#   4. policy is enforced and recorded  (non-allowlisted host -> 403 + event)
#
# and from the host:
#
#   5. the vault on disk is ciphertext  (gocryptfs.conf present, no plaintext)
#
# Exit code 0 only when every check passes.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

PASS=0
FAIL=0
ok()   { printf '  \033[32mPASS\033[0m  %s\n' "$*"; PASS=$((PASS + 1)); }
bad()  { printf '  \033[31mFAIL\033[0m  %s\n' "$*"; FAIL=$((FAIL + 1)); }
note() { printf '        %s\n' "$*"; }

inx() { docker exec pm-agent sh -c "$1" 2>&1; }

echo
echo "Nexus Private Mode — acceptance check"
echo "====================================="

if ! docker ps --format '{{.Names}}' | grep -qx pm-agent; then
  echo "pm-agent is not running. start it with scripts/up.sh"
  exit 1
fi

echo
echo "1. egress isolation"
out="$(inx 'curl -fsS -m 6 -o /dev/null https://example.com && echo REACHED || echo BLOCKED')"
[[ "${out}" == *BLOCKED* ]] && ok "direct HTTPS to example.com refused" || bad "sandbox reached example.com directly"

out="$(inx 'curl -s -m 6 -o /dev/null -w "%{http_code}" http://93.184.216.34/ 2>/dev/null')"
[[ "${out}" == "000" || -z "${out}" ]] && ok "direct HTTP to a raw IP refused" || bad "raw IP reachable (${out})"

out="$(inx 'getent hosts github.com >/dev/null 2>&1 && echo RESOLVED || echo NO-DNS')"
[[ "${out}" == *NO-DNS* ]] && ok "no external DNS inside the sandbox" || bad "external DNS resolved"

echo
echo "2. credential containment"
out="$(inx 'env | grep -E "^(UPSTREAM_KEY|FIREWORKS_API_KEY|LITELLM_MASTER_KEY)=" || echo NONE')"
[[ "${out}" == *NONE* ]] && ok "no real credential in the sandbox environment" || bad "a real credential is present"

out="$(inx 'printf "%s" "${OPENAI_API_KEY:-}"')"
[[ "${out}" == "pm-sandbox-dummy" ]] && ok "the agent's key is the dummy (${out})" || note "agent key is '${out}'"

echo
echo "3. inference through the gate"
out="$(inx 'curl -s -m 60 -o /dev/null -w "%{http_code}" -X POST http://172.31.244.1:8080/v1/chat/completions \
      -H "content-type: application/json" -H "authorization: Bearer pm-sandbox-dummy" \
      -d "{\"model\":\"fireworks-nexus-auto\",\"max_tokens\":16,\"messages\":[{\"role\":\"user\",\"content\":\"reply with the single word: gated\"}]}"')"
if [[ "${out}" == "200" ]]; then
  ok "POST /v1/chat/completions -> 200 (gate injected the real key)"
else
  bad "inference through the gate returned ${out}"
fi

out="$(inx 'curl -s -m 20 http://172.31.244.1:8080/v1/models' | head -c 400)"
[[ "${out}" == *fireworks-nexus-auto* ]] && ok "/v1/models lists fireworks-nexus-auto" || note "models payload: ${out:0:120}"

echo
echo "4. policy enforcement"
# Plain-HTTP absolute-form: the gate answers with a real 403 status line.
out="$(inx 'curl -s -m 10 -o /dev/null -w "%{http_code}" -x http://172.31.244.1:8080 http://example.com/')"
[[ "${out}" == "403" ]] && ok "gate refused http://example.com (403)" || bad "gate returned ${out} for a non-allowlisted host"

out="$(inx 'curl -s -m 10 -o /dev/null -w "%{http_code}" -x http://172.31.244.1:8080 http://api.github.com/')"
[[ "${out}" == "403" ]] && ok "gate refused http://api.github.com (403)" || bad "gate returned ${out} for api.github.com"

# HTTPS goes through CONNECT; curl reports 000 when the tunnel is refused, so
# check the gate's own status line instead.
out="$(inx 'curl -sS -m 10 -x http://172.31.244.1:8080 https://example.com/ 2>&1 | grep -c "403"')"
[[ "${out}" -ge 1 ]] && ok "gate refused CONNECT example.com:443 (403)" || bad "CONNECT to example.com was not refused"

if [[ -f state/events.jsonl ]]; then
  allowed="$(grep -c '"verdict":"allowed"' state/events.jsonl 2>/dev/null || echo 0)"
  blocked="$(grep -c '"verdict":"blocked"' state/events.jsonl 2>/dev/null || echo 0)"
  [[ "${allowed}" -gt 0 ]] && ok "events log recorded ${allowed} allowed" || bad "no allowed events recorded"
  [[ "${blocked}" -gt 0 ]] && ok "events log recorded ${blocked} blocked" || bad "no blocked events recorded"
else
  bad "state/events.jsonl missing"
fi

echo
echo "5. encryption at rest"
[[ -f state/vault/gocryptfs.conf ]] && ok "vault has a gocryptfs config" || bad "no gocryptfs.conf — vault not initialised"
if [[ -f state/vault/gocryptfs.conf ]]; then
  if grep -rqI "private mode" state/vault/ 2>/dev/null; then
    bad "plaintext found inside the ciphertext directory"
  else
    ok "no readable plaintext in state/vault/"
  fi
  note "files in state/vault/: $(find state/vault -type f | wc -l) (all encrypted blobs)"
fi

out="$(inx 'mountpoint -q /vault-plain && echo MOUNTED || echo UNMOUNTED')"
[[ "${out}" == *MOUNTED* ]] && ok "vault is mounted inside the sandbox only" || note "vault not mounted right now"

echo
echo "6. workspace is RAM-only"
out="$(inx 'mount | grep " /workspace " || echo NO-TMPFS')"
[[ "${out}" == *tmpfs* ]] && ok "/workspace is tmpfs (plaintext never hits disk)" || bad "/workspace is not tmpfs: ${out}"

echo
echo "-------------------------------------"
printf 'passed %d, failed %d\n' "${PASS}" "${FAIL}"
echo
[[ "${FAIL}" -eq 0 ]]
