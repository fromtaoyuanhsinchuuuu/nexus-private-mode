# Nexus Private Mode

> Fireworks Ultra-fast Buildathon · Indie track · 2026-12-14 → 2026-12-21

Your coding agent can read your entire home directory and call any URL it
wants. **Nexus Private Mode** runs the agent somewhere it can't: an isolated
sandbox where the only network exit is an audited gate to your inference
provider, the credential never enters the sandbox, and the only thing that
persists is encrypted.

```
                 host
  ┌───────────────────────────────────────────────────────────────────────┐
  │                                                                       │
  │   docker network "core" (internal: true — no route off-host)          │
  │   ┌─────────────────────────────┐                                     │
  │   │ pm-agent                    │                                     │
  │   │   opencode (uid 1000)       │                                     │
  │   │   /workspace = tmpfs        │  no credential, no internet         │
  │   │   /vault-plain = gocryptfs  │                                     │
  │   └──────────┬──────────────────┘                                     │
  │              │  the one permitted route                               │
  │              │  172.31.244.1:8080                                    │
  │   ┌──────────▼──────────────────┐        ┌──────────────────────────┐ │
  │   │ pm-gate (host network)      │───────▶│ inference gateway        │ │
  │   │  /v1/*  → upstream + key    │  only  │ 127.0.0.1:4000           │ │
  │   │  CONNECT → allowlist only   │        │ → Fireworks Nexus Auto   │ │
  │   │  everything else → 403      │        └──────────────────────────┘ │
  │   └──────────┬──────────────────┘                                     │
  │              │ JSONL events                                           │
  │   ┌──────────▼──────────────────┐        ┌──────────────────────────┐ │
  │   │ monitoring panel            │        │ state/vault/            │ │
  │   │ 127.0.0.1:7788 · kill switch│        │  gocryptfs ciphertext    │ │
  │   └─────────────────────────────┘        └──────────────────────────┘ │
  └───────────────────────────────────────────────────────────────────────┘
```

## The four properties

**1. No egress except the gate.** `pm-agent` is attached only to a Docker
network declared `internal: true`. It has no default route off the host and no
external DNS. The gate is the single reachable address, and it is reachable
only on the bridge address of that internal network. This is not a policy the
agent is asked to respect; there is no route to violate.

**2. The sandbox holds no credential.** The gate injects
`Authorization: Bearer <key>` on every inference request and discards whatever
the sandbox sent, so the agent is configured with `OPENAI_API_KEY=pm-sandbox-dummy`
and works anyway. The real key exists in one place: a 0600 file on the host that
only the gate container reads. It is not in the image, the compose file, the
event log, or the panel.

**3. Encryption at rest, by default.** The agent's working tree is a tmpfs
mount — plaintext exists in RAM and never reaches the disk. A mirror loop copies
it every 5 s into a gocryptfs volume whose ciphertext is the only durable copy.
Stop the stack and what remains on disk is encrypted blobs plus
`gocryptfs.conf`.

**4. Fail-closed, and visible.** Unknown paths, unlisted hosts, malformed
requests and upstream failures all refuse. Every verdict — allowed or blocked —
is one JSON line with timestamp, host, method, status and byte count. The panel
streams those events, shows the live policy, and carries the kill switch.

## Quick start

```bash
./scripts/provision-key.sh   # store the inference key once, 0600, host-only
./scripts/up.sh              # build + start gate and sandbox
./scripts/verify.sh          # prove all six properties, from inside the sandbox
./scripts/ui.sh              # monitoring panel on http://127.0.0.1:7788/
./scripts/killswitch.sh      # mirror, seal the vault, stop everything
```

`provision-key.sh` reads the key from the inference gateway this machine already
runs. Point it elsewhere with `PM_KEY_SOURCE_CONTAINER` / `PM_KEY_SOURCE_VAR`,
or write `~/.config/nexus-private-mode/env` yourself:

```bash
UPSTREAM_KEY=<your inference key>
```

## Configuration

| Variable | Where | Meaning |
| --- | --- | --- |
| `BIND` / `PORT` | gate | listen address, default `172.31.244.1:8080` |
| `UPSTREAM` | gate | inference base URL, default `http://127.0.0.1:4000` |
| `UPSTREAM_KEY` | gate | credential injected upstream; never leaves the host |
| `ALLOWLIST` | gate | extra `CONNECT` hosts beyond the upstream host |
| `PM_UI_PORT` | panel | panel port, default `7788`, loopback only |
| `PM_SYNC_INTERVAL` | sandbox | tmpfs → vault mirror period, default `5` s |

### Pointing the gate straight at Fireworks

The default upstream is a local OpenAI-compatible gateway, because that is what
this machine runs. To talk to Fireworks directly, set:

```
UPSTREAM=https://api.fireworks.ai/inference
UPSTREAM_KEY=<fireworks API key>
```

Nothing else changes: the sandbox still only sees `http://172.31.244.1:8080/v1`.

## Inside the sandbox

```bash
docker exec -it pm-agent bash
# opencode is on PATH; it already points at the gate
opencode
```

## Threat model — read this before trusting it

What it defends against: an agent (or a dependency it installs) trying to reach
the network, exfiltrate a credential, or leave readable files on disk. Those are
structurally blocked, not just discouraged.

What it does **not** defend against, and is documented rather than hidden:

- **The sandbox is not a hostile-code jail.** It keeps `SYS_ADMIN` and
  `/dev/fuse` so gocryptfs can mount, which is a wide capability inside the
  container. It is scoped to a throwaway container, but a kernel-level container
  escape is out of scope.
- **The host's SSH port is reachable from the sandbox.** Docker's internal
  network blocks off-host traffic but not the host itself; the only host port
  that answered was 22. Harden with `scripts/harden-host.sh` or firewall the
  bridge address.
- **While the stack runs, the agent can read its own workspace** — that is the
  point of a workspace, and the mounted vault mirrors it, so the vault adds no
  exposure while mounted. What it protects is data *at rest*: after the kill
  switch, the only thing left on disk is ciphertext.
- **The gate sees plaintext inference traffic** (it is a reverse proxy on
  loopback). It does not log prompts, bodies or headers.

## Built with

Fireworks Nexus — the coding agent that wrote this project, and the agent inside
the demo sandbox, both route model calls through Nexus Auto. Measured usage,
with the queries that produce it, is in
[docs/usage-proof.md](docs/usage-proof.md). See [docs/plan.md](docs/plan.md) for
the build log, [docs/demo.md](docs/demo.md) for the video, and
[glossary.md](glossary.md) for terminology.
