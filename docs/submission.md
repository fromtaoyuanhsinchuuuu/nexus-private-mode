# Submission

Fireworks Ultra-fast Buildathon — **Indie** track.
Model option registered: **Nexus Auto — open and closed weights**.
Demo video: `nexus-private-mode-demo.mp4` (2:47, captions, no narration track).

## One line

Nexus Private Mode runs a coding agent in a sandbox with exactly one network
exit — an audited gate that holds the inference key — and nothing readable at
rest.

## 01 · The problem

A coding agent runs with your privileges. It reads your files and it can call
any URL it likes, including one an attacker planted in a dependency, an issue
comment or a README. The inference key usually sits in its environment, so one
bad tool call is enough to leak the key or the repository. "Please don't
exfiltrate" is not a security control, and neither is a `.gitignore`.

Who this is for: developers who want the agent to genuinely build and test code
— install, run tests, iterate — without handing it the network or the key.

## 02 · The walkthrough

Four properties, each structural rather than advisory:

1. **No egress except the gate.** The agent container joins only a Docker
   network declared `internal: true`. It has no default route off the host and
   no external DNS, so there is no route to misuse. The gate is a reverse proxy
   for `/v1/*` (injecting the credential) and an allowlist-only forward proxy
   for everything else; the allowlist is empty by default. The inference host is
   deliberately *not* in the allowlist, so the sandbox cannot use the gate to
   tunnel back to the host's loopback services.
2. **No credential inside.** The agent is configured with a dummy key and works
   anyway, because the gate discards the sandbox's `Authorization` header and
   injects the real one. The key lives in one 0600 file on the host.
3. **Encrypted at rest.** The working tree is tmpfs; a guarded mirror copies it
   into a gocryptfs volume every 5 s and once more before unmounting. After the
   kill switch, the disk holds ciphertext and nothing else. Restarting restores
   the tree from that ciphertext.
4. **Fail-closed and observable.** Every verdict is one JSON line, streamed to a
   loopback-only panel with live policy, counters and a kill switch.

### How Fireworks Nexus was used with my coding agent

- The project was written by a coding agent connected to Fireworks Nexus with
  the model set to **Nexus Auto** — architecture, code, debugging and this
  document. Measured in the build session: **459 requests, 30.8M tokens, 457
  successes**, upstream `api.fireworks.ai/inference/v1` model
  `accounts/fireworks/routers/auto` (see `docs/usage-proof.md`).
- The agent *inside* the demo sandbox also runs on Nexus Auto, but it reaches it
  only through the gate: `baseURL http://172.31.244.1:8080/v1`, model
  `fireworks-nexus-auto`, dummy key. So the same isolation that protects the
  repository also protects the model credential, and Nexus Auto still serves the
  sandbox's work.

## 03 · The working demo

Recorded end to end on the real stack, no mock output:

- `./scripts/up.sh` — both containers start; `pm-agent` is on the internal
  network, `pm-gate` is the only exit.
- Inside the sandbox: `env | grep API_KEY` shows the dummy, `curl` fails with
  "Could not resolve host", `getent hosts github.com` reports no DNS.
- A real task: OpenCode writes `parse_slog.py` and `test_parse_slog.py`, runs
  `python3 -m pytest -q` → `4 passed`. Its model calls appear in the panel as
  `ALLOWED`; nothing else leaves the sandbox.
- Three exfiltration attempts (`webhook.site`, `api.github.com`,
  `169.254.169.254`) — all `403`, all logged, panel counters move.
- `grep` inside the ciphertext finds no plaintext; `./scripts/verify.sh` →
  **15 checks, 0 failures**; the kill switch mirrors, seals and stops; start
  again and the workspace is restored from ciphertext.

## 04 · My favorite Nexus feature

**My favorite feature about Fireworks Nexus is Nexus Auto.** One endpoint routed
every step of this build, so I never picked a model per task — planning, code
generation, test writing and debugging all went to `routers/auto`. Example from
this build: the sandboxed agent ran
`opencode run --model gate/fireworks-nexus-auto "…create parse_slog.py…"`, the
gate forwarded it to Nexus Auto, and the agent wrote the module plus four
passing pytest tests — while the sandbox itself had no route to the internet.

## Limits, stated plainly

- The sandbox is not a hostile-code jail: it keeps `SYS_ADMIN`, `/dev/fuse` and
  an unconfined AppArmor profile so gocryptfs can mount. Scoped to a throwaway
  container, but a kernel-level escape is out of scope.
- The host's SSH port is reachable from the sandbox unless
  `scripts/harden-host.sh` is applied. Documented, not hidden.
- While running, the agent can read its own workspace; the vault protects data
  at rest, not a live sandbox from its own user.
- The demo's gate forwards to the local OpenAI-compatible gateway on this
  machine, which holds the Nexus key and routes to
  `accounts/fireworks/routers/auto`. Pointing the gate straight at
  `https://api.fireworks.ai/inference` is a two-variable change (`UPSTREAM`,
  `UPSTREAM_KEY`); the sandbox is unchanged.

## Links

- Repository: https://github.com/fromtaoyuanhsinchuuuu/nexus-private-mode
- Verification: `./scripts/verify.sh` → 15/15
- Usage proof: `docs/usage-proof.md`
- Glossary: `glossary.md`

## Submission record

- Submitted to HackerSquad (Fireworks Ultra-fast Buildathon, Indie track) on
  2026-12-15 22:15:26 GMT+8, deadline 2026-12-21 07:59 UTC.
- Demo video take: `project_rec_cmxoqzjv60010ps23i6ykp4lm-2026-12-15T141028.mp4`
  (1920×1080, 2:51, screen share + camera tile, −23.4 dB mean audio).
- Draft id `cmxoqzjv60010ps23i6ykp4lm`; project status "Submitted".

## Contributors

Listed in the same order as the HackerSquad team roster on the submitted project:

- **Higoburo** (`fromtaoyuanhsinchy`, lead) — architecture, implementation, demo,
  video, submission.
- **Ayibike Kuannixibaike** — team member on the submitted roster.
- **吳博軒** — team member on the submitted roster.

Only the lead wrote code in this repository; the other two are carried on the
submission roster, so they are named here to keep the two lists identical.

<!-- If a teammate contributes code, docs or the demo later, describe it next to
     their name here: every contributor must be listed. -->
