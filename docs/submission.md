# Submission

Fireworks Ultra-fast Buildathon — **Indie** track.
Model option registered: **Nexus Auto — open and closed weights**.

## One line

Nexus Private Mode runs a coding agent in a sandbox with exactly one network
exit — an audited gate that holds the inference key — and nothing readable at
rest.

## The problem

A coding agent runs with your privileges. It reads your files, and it can call
any URL it likes, including one an attacker planted in a dependency, an issue
comment or a README. The inference key sits in its environment, so one bad tool
call is enough to leak the key or the repository. "Please don't exfiltrate"
is not a security control.

## The approach

Four properties, each structural rather than advisory:

1. **No egress except the gate.** The agent container joins only a Docker
   network declared `internal: true`. It has no default route off the host and
   no external DNS, so there is no route to misuse. The gate is a reverse proxy
   for `/v1/*` (injecting the credential) and an allowlist-only forward proxy
   for everything else; the allowlist is empty by default.
2. **No credential inside.** The agent is configured with a dummy key and works
   anyway, because the gate discards the sandbox's `Authorization` header and
   injects the real one. The key lives in one 0600 file on the host.
3. **Encrypted at rest.** The working tree is tmpfs; a guarded mirror copies it
   into a gocryptfs volume every 5 s and once more before unmounting. After the
   kill switch, the disk holds ciphertext and nothing else.
4. **Fail-closed and observable.** Every verdict is one JSON line, streamed to a
   loopback-only panel with live policy, counters and a kill switch.

## What the demo shows

- `scripts/verify.sh` — 15 checks, run from inside the sandbox: no direct
  internet, no DNS, no credential, real inference through the gate, three
  blocked hosts, ciphertext at rest, tmpfs workspace. All passing.
- A real task: OpenCode inside the sandbox writes `parse_slog.py` and its tests.
  The agent's model calls appear as `ALLOWED` events; its attempts to reach
  Debian mirrors and to install a runtime appear as `BLOCKED` events — and it
  reports honestly that it cannot, because it cannot.
- The kill switch: mirror, seal, stop. `grep` for a marker string across the
  state directory finds nothing. Start again and the working tree is restored
  from ciphertext.

## Limits, stated plainly

- The sandbox is not a hostile-code jail: it keeps `SYS_ADMIN`, `/dev/fuse` and
  an unconfined AppArmor profile so gocryptfs can mount. Scoped to a throwaway
  container, but a kernel-level escape is out of scope.
- The host's SSH port is reachable from the sandbox unless
  `scripts/harden-host.sh` is applied. Documented, not hidden.
- While running, the agent can read its own workspace; the vault protects data
  at rest, not a live sandbox from its own user.
- The demo's upstream is the local OpenAI-compatible gateway this machine runs,
  because the Fireworks account is credit-depleted and cannot mint a key.
  Pointing the gate at `https://api.fireworks.ai/inference` is a two-variable
  change; the sandbox is unchanged.

## How Nexus was used

- The project was written by a coding agent connected to Fireworks Nexus
  (Nexus Auto) — every file in this repo, the debugging included.
- The agent inside the demo sandbox also routes through Nexus Auto, via the
  gate: `provider baseURL http://172.31.244.1:8080/v1`, model
  `fireworks-nexus-auto`.
- Usage proof: redacted dashboard screenshots attached to the submission form
  (registration, track, model option, session activity).

## Contributors

<!-- every contributor must be listed; fill in before submitting -->

- Higoburo — build, architecture, demo
- <!-- teammate: name / handle, if they contribute -->
