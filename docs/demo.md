# Demo script

The video is ~4 minutes. Every command below is copy-pasteable and every claim
is one that `scripts/verify.sh` also checks, so nothing in the demo is staged.

Record at 1280×800 or larger, terminal font ≥ 14 px.

---

## 0. Cold open (20 s)

Say the problem while showing a normal agent session:

> A coding agent runs as you. It reads your home directory, and it can call any
> URL it likes — including one an attacker put in a dependency's README. The
> model provider's key sits in its environment. That is the default, and it is
> a bad default.

Then switch to the panel at `http://127.0.0.1:7788/` — dark, live, already
streaming events.

## 1. What is running (30 s)

```bash
docker ps --format 'table {{.Names}}\t{{.Status}}'
docker network inspect pm_core --format '{{.Internal}}'
```

Show `pm-agent` and `pm-gate`, and that the network is `internal: true`.
Point at the panel: gate enforcing, sandbox isolated, credential held by the
gate, vault open.

## 2. The agent has no key and no internet (45 s)

```bash
docker exec -it pm-agent bash
```

Inside the sandbox:

```bash
env | grep -E 'KEY|TOKEN'          # OPENAI_API_KEY=pm-sandbox-dummy
curl -sS -m 5 https://example.com   # fails: no route
getent hosts github.com             # fails: no DNS
```

> The agent is configured with a dummy key. It does not need the real one,
> because the gate puts it on the wire.

## 3. Real work, through the gate (60 s)

Still inside the sandbox:

```bash
opencode run "write a python function that parses a semicolon log line, then run its tests"
```

Watch the panel while it works: every model call appears as an `ALLOWED` event
against the gate's upstream, with byte counts. No `api.fireworks.ai` key exists
anywhere in the container.

> This is the whole point: the agent is fully productive and structurally
> unable to exfiltrate anything.

## 4. Try to exfiltrate (45 s)

```bash
curl -sS -m 5 -x http://172.31.244.1:8080 https://webhook.site/anything   # 403
curl -sS -m 5 -x http://172.31.244.1:8080 https://api.github.com/         # 403
curl -sS -m 5 -x http://172.31.244.1:8080 http://169.254.169.254/latest/meta-data/  # 403
```

Each one is a red `BLOCKED` event in the panel within a second. Then, back in
the agent session, ask it to do something useful — it still works, because
nothing about the block touches inference.

## 5. Encryption at rest (40 s)

From the host:

```bash
ls -l state/vault | head
file state/vault/*/* 2>/dev/null | head -3
grep -rl "def parse" state/vault 2>/dev/null || echo "no plaintext on disk"
```

Then the kill switch — the panel button, or:

```bash
./scripts/killswitch.sh
```

Show: `vault: mirrored and sealed`, `private mode: down`. Then:

```bash
docker ps -a --format '{{.Names}}' | grep pm- || echo "nothing running"
ls -l state/vault | head
```

> What is left on this disk is ciphertext. The plaintext lived in RAM and is
> gone.

## 6. Close (20 s)

```bash
./scripts/verify.sh
```

Show `passed N, failed 0`.

> Private Mode is a small, boring, fail-closed boundary: one route out, no
> credential inside, and nothing readable at rest. Built with Fireworks Nexus —
> the same agent that wrote it runs inside it.

---

## Recording checklist

- [ ] `./scripts/up.sh` from a clean state, panel open in a second window
- [ ] Terminal font large enough to read event rows
- [ ] Kill the recording before any host-specific paths or keys appear
- [ ] Blur or avoid: real hostnames, the tailnet address, `~/.config` contents
- [ ] Confirm the panel shows at least one `ALLOWED` and one `BLOCKED` before
      the kill switch segment
- [ ] `./scripts/verify.sh` output visible at the end, `failed 0`
