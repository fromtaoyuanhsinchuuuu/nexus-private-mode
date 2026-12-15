# Build Plan — Private Mode (Buildathon Indie track)

Deadline: **2026-12-21 07:59 UTC (15:59 台灣)**. Submit early — target 12/20.
Rules: new project started in build week; agent connected to Nexus for the
build; public GitHub repo + demo video on HackerSquad + redacted Nexus usage
proof.

## Architecture decisions (already verified on DGX)

- **Isolation = Docker** (user is in docker group, no sudo needed; server
  v29.6.2). Agent container on an internal network with no internet;
  gate container is the only one with an external route.
- **gocryptfs works inside the container**: `/dev/fuse` exists (crw-rw-rw-);
  ship the gocryptfs binary in the image, `--device /dev/fuse`, run as root
  in container. Plaintext mount only while running.
- **Workspace tmpfs**: agent works in `/workspace` on tmpfs; a sync daemon
  mirrors changes into the vault (gocryptfs) so at-rest is always ciphertext.
- **Gate = Node MITM HTTPS proxy** with local CA. Allowlist hosts:
  `api.fireworks.ai` (+ `nexus.fireworks.ai`, `registry.npmjs.org`/pip
  optional — decide: default deny, flag `--allow` per run). Injects
  `Authorization: Bearer <FIREWORKS_API_KEY>` so the sandbox holds no key.
  Emits events: `{ts, verdict: allowed|blocked, host, method, path, bytes}`.
- **Agent**: OpenCode inside the container, provider baseURL
  `http://gate:4000/v1`, model `accounts/fireworks/models/auto` (Nexus Auto
  via the Fireworks API). Alternative demo path: `nexus opencode` inside the
  sandbox once we verify how nexus CLI authenticates (may hold a token —
  would weaken the "no credentials in sandbox" claim; the gate-injected key
  path is the product story).
- **Web UI**: single Node server on 127.0.0.1 (port TBD, re-check service
  inventory right before binding), WebSocket event stream + kill switch.

## Day plan

- [ ] **D1 (12/15)**: repo scaffold, gate proxy core (allowlist + MITM +
      key injection + event log), docker compose for sandbox+gate, smoke
      test: curl through gate OK, curl elsewhere blocked.
- [ ] **D2 (12/16)**: agent container image (opencode + node), OpenCode
      running a task through the gate; gocryptfs vault mount + tmpfs sync.
- [ ] **D3 (12/17)**: Web UI (events, vault status, sandbox status, kill
      switch); event persistence (JSONL audit log).
- [ ] **D4 (12/18)**: acceptance tests w/ synthetic data (from the original
      spec: isolation, no exfil, fail-closed on gate failure, lock-on-stop);
      kill-switch demo; DNS/UDP exfil attempts blocked (gate only proxies
      HTTP(S) — also block direct DNS by container network config).
- [ ] **D5 (12/19)**: README, architecture doc, cleanup, public repo,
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
