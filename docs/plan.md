# Build Plan — Private Mode (Buildathon Indie track)

Deadline: **2026-12-21 07:59 UTC (15:59 台灣)**. Submit early — target 12/20.
Rules: new project started in build week; agent connected to Nexus for the
build; public GitHub repo + demo video on HackerSquad + redacted Nexus usage
proof.

## Architecture (settled 12/15, verified on DGX)

```
pm-agent  (docker network "core", internal:true)  ──▶  pm-gate  (host net)
   opencode, uid 1000, no credential                    172.31.244.1:8080
   /workspace tmpfs, /vault-plain gocryptfs                │
                                                           ▼
                                              http://127.0.0.1:4000
                                              (local gateway → Nexus Auto)
```

- **Isolation = Docker.** The user is in the docker group, so no sudo is
  needed. `pm-agent` joins only `core`, declared `internal: true`: no default
  route off-host, no external DNS. Verified from inside: `https://example.com`
  unreachable, raw-IP HTTP unreachable, `getent hosts github.com` fails.
- **Subnet `172.31.244.0/24`**, chosen after enumerating every existing docker
  network (`172.31.240.0/24` is taken by an unrelated stack). The gate binds
  the bridge address `172.31.244.1:8080`, not `0.0.0.0`, so nothing else on the
  host or LAN can use it.
- **The gate is not a TLS MITM.** Earlier plan said "local CA"; the shipped
  design is simpler and needs no CA, no certificate distribution and no
  `NODE_EXTRA_CA_CERTS` inside the sandbox:
  - `/v1/*` in origin form → reverse-proxied to `UPSTREAM` with
    `Authorization: Bearer <UPSTREAM_KEY>` injected and the sandbox's own
    header discarded (streaming/SSE piped through).
  - absolute-form `http://` and `CONNECT host:port` → forwarded only if the
    host is on the allowlist, else `403` + a `blocked` event.
  - everything else → `403`. Fail-closed by default.
- **Credential containment.** `UPSTREAM_KEY` lives in
  `~/.config/nexus-private-mode/env` (0600) and is read only by the gate
  container. The sandbox is configured with `OPENAI_API_KEY=pm-sandbox-dummy`
  and still works, because the gate overwrites the header.
- **Upstream = the local OpenAI-compatible gateway at `127.0.0.1:4000`**,
  which routes `fireworks-nexus-auto` (Nexus Auto). This is what makes the
  demo possible on this machine: the Fireworks account itself is
  `CREDIT_DEPLETED`, so a personal Fireworks key cannot be minted
  (`Failed to create personal API key — account is suspended`). Pointing the
  gate straight at `https://api.fireworks.ai/inference` with a real key is a
  one-line change (`UPSTREAM` + `UPSTREAM_KEY`), documented in the README.
- **gocryptfs inside the container**: static build (arm64 here — BuildKit's
  `TARGETARCH` must not be defaulted), `/dev/fuse` device + `SYS_ADMIN` so the
  mount works in the container's own namespace. The passphrase is a host 0600
  file mounted read-only; only the container's root process can read it.
- **Workspace tmpfs + mirror.** `/workspace` is tmpfs (4 GB): plaintext never
  reaches the disk. A mirror loop `rsync`s it into `/vault-plain` every 5 s,
  guarded by `mountpoint -q` so it can never write plaintext into the
  ciphertext directory. On SIGTERM it mirrors once more and unmounts.
- **Web UI**: dependency-free Node server on `127.0.0.1:7788` (port checked
  against the service inventory and live `ss` before binding). SSE event
  stream, live policy, gate/sandbox/vault cards, kill switch.
- **Known exposure, documented not hidden**: from inside the sandbox the only
  host port that answers is 22 (SSH). `scripts/harden-host.sh` closes it with
  an iptables chain (needs sudo; optional).

## Day plan

- [x] **D1 (12/15)**: repo scaffold, gate proxy core (allowlist + key
      injection + event log), docker compose for sandbox+gate, smoke test:
      inference through the gate OK, everything else blocked and logged.
- [x] **D2 (12/15)**: agent container image (opencode + gocryptfs + rsync),
      gocryptfs vault mount, tmpfs workspace, mirror loop, kill switch.
- [x] **D3 (12/15)**: Web UI (events, vault status, sandbox status, kill
      switch); event persistence (JSONL audit log).
- [x] **D4 (12/15)**: acceptance tests w/ synthetic data (from the original
      spec: isolation, no exfil, fail-closed on gate failure, lock-on-stop);
      kill-switch demo; DNS/UDP exfil attempts blocked (gate only proxies
      HTTP(S) — also block direct DNS by container network config).
      `scripts/verify.sh`: 15/15 passing, including a full seal/restore cycle.
- [x] **D5 (12/15)**: README, architecture doc, cleanup, public repo,
      full dry-run of the demo script; record Nexus usage screenshots.
- [ ] **D6 (12/20)**: demo video + HackerSquad submission. Buffer day.

## Submission checklist

- [ ] Public GitHub repo (this one) with clear README + demo gif
- [ ] Project overview: intended user, problem, approach
- [ ] Demo video on HackerSquad: problem → run with real input → specific
      Nexus usage shown → limits
- [ ] Builder/track info: track=Indie, coding agent=OpenCode, model option
      (open-only vs open+closed — pick and record)
- [ ] Redacted Nexus dashboard screenshots + note connecting Nexus activity
      to the project (the build itself is done through Nexus Auto)
- [ ] Team status confirmed in dashboard (solo vs team, designate submitter)


## Confirmed registration (dashboard, 2026-12-15)

- Application **Approved**; track **Indie**; model option **Nexus Auto — open and closed weights**; registration Confirmed (submitted 12/14 09:30 UTC).
- Team: **2 of 5 registered** — team creator (Higoburo) + one teammate (Indie track, registered, awaiting own decision). Team code kept out of this repo; see dashboard.
- Booster: invite-5-friends (1/5) for Day-0 Ultra-fast; optional.
- Each builder needs their own Nexus account/pass; submission must list every contributor.

## Open questions

- Team: who's registered with our team code? (check dashboard)
- Model option on the registration form: open-weight only vs open+closed.
- Whether `nexus` CLI inside sandbox is feasible without exposing a token
  (nice-to-have; gate-injected key is the primary path).
