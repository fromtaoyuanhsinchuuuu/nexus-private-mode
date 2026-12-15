# Private Mode — a fail-closed workspace for your coding agent

> Fireworks Ultra-fast Buildathon · Indie track · 2026-12-14 → 2026-12-21

Your coding agent can read your entire home directory and call any URL it
wants. **Private Mode** runs the agent somewhere it can't: an isolated
sandbox where the only network exit is an audited gate to your inference
provider, and the only disk that persists is encrypted.

```
┌────────────────────── Docker: internal network (no internet) ─────────┐
│                                                                       │
│  ┌── agent ──────────────┐          ┌── gate (only internet access) ─┐│
│  │ opencode + nexus      │──HTTPS──▶│ allowlist: api.fireworks.ai    ││
│  │ workspace = tmpfs     │  proxy   │ injects API key (agent never   ││
│  │ no credentials inside │          │ holds it) · audit log          ││
│  └───────────┬───────────┘          └───────────────┬───────────────┘│
│              │                                       │                │
│        gocryptfs vault                        everything else        │
│      (encrypted at rest on host)             = BLOCKED + logged      │
└───────────────────────────────────────────────────────────────────────┘
                                   ▲
                          Web UI: live events, kill switch
```

## Why

- **Least privilege by construction.** The agent container has no route to
  the internet except the gate. Not "prompted not to exfiltrate" — unable to.
- **Credentials never enter the sandbox.** The gate terminates TLS with a
  local CA and injects the `Authorization` header. The agent sees a plain
  OpenAI-compatible endpoint at `http://gate:4000/v1` and nothing else.
- **Encrypted at rest.** Sessions and files live in a tmpfs workspace; a
  gocryptfs vault persists the encrypted copy. Stop the sandbox → plaintext
  disappears, ciphertext stays.
- **Fail-closed, and you can watch it.** Every blocked connection is an
  event in the dashboard. Kill switch tears everything down in one click.

## What the demo shows

1. Start Private Mode. The Web UI shows sandbox up, vault unlocked, gate armed.
2. Run a real coding task with OpenCode connected to Fireworks Nexus
   (model calls flow through the gate — green events).
3. From inside the sandbox, attempt to reach an arbitrary external host
   (webhook.site, DNS exfil, pip install) — every attempt is blocked and
   logged, the coding task continues unaffected.
4. Hit the kill switch. Containers die, vault locks; on-disk output is
   gocryptfs ciphertext, nothing readable remains.

## Status / plan

See [docs/plan.md](docs/plan.md) for the day-by-day build plan and
[glossary.md](glossary.md) for terminology.

Built with [Fireworks Nexus](https://fireworks.ai/product/nexus) — the
coding agent that builds this project (and the one in the demo sandbox)
routes through Nexus Auto.
