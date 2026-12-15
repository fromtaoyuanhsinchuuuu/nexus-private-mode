# Demo video

Final cut: `nexus-private-mode-demo.mp4` — 2:47, 1680×1050, screencast with a
caption bar and an `edge-tts` narration track (the captions are the same script,
so the video works muted).

The submitted recording is this cut as captured by the HackerSquad in-browser
recorder (screen share + camera tile, 1920×1080, 2:51, −23.4 dB mean level):
`project_rec_cmxoqzjv60010ps23i6ykp4lm-2026-12-15T141028.mp4` in the event's
`hackersquadcontent` bucket.

The recording is a real session of the real stack: every line on screen was
produced by the running containers, and every claim in it is also checked by
`scripts/verify.sh`. Nothing is staged, and no output is typed by hand.

## Structure

| Time | Section | What is on screen |
| --- | --- | --- |
| 0:00 | Title | Nexus Private Mode — "A coding agent with exactly one way out." |
| 0:04 | 01 · The problem | Agents run as you, hold the key, and can call any URL |
| 0:15 | 02 · What I built | Two containers, the gate, gocryptfs, the panel; Nexus Auto behind the gate |
| 0:30 | 03 · Working demo | The eight-step walkthrough below, with captions |
| 2:23 | 04 · Favorite feature | "My favorite feature about Fireworks Nexus is Nexus Auto…" + build numbers |
| 2:39 | End card | One route out · no key inside · nothing readable at rest |

## The recorded walkthrough

1. `./scripts/up.sh` — both containers come up.
2. `docker ps --filter name=pm-` and
   `docker network inspect pm_core --format 'internal={{.Internal}}'`.
3. `docker exec -it -u agent -e HOME=/home/agent pm-agent bash`, then
   `env | grep -E 'API_KEY|TOKEN'` → `pm-sandbox-dummy`;
   `curl https://example.com/` → could not resolve; `getent hosts github.com` →
   no DNS.
4. `opencode run --model gate/fireworks-nexus-auto --auto "…parse_slog.py…"`
   → the agent writes the module and its tests, `pytest -q` → `4 passed`.
5. Three exfiltration attempts through the gate (`webhook.site`,
   `api.github.com`, `169.254.169.254`) → `403` each.
6. `docker run … grep -rl def state/vault` → nothing: the disk holds ciphertext.
7. `./scripts/verify.sh` → `passed 15, failed 0`.
8. `./scripts/killswitch.sh` → mirror, seal, stop; then `./scripts/up.sh`
   restores the workspace from ciphertext.

## Captions

The caption bar is a one-line HTML strip under the terminal mirror, driven by a
small local server (`POST /caption`) so the text always matches what is
happening. The narration is synthesised from the same caption script with
`edge-tts` and muxed in at the segment boundaries, so audio and captions agree.

## Re-recording

The rig used here: `Xvfb :81` at 1680×1050 with openbox, a Chrome app window
showing `http://127.0.0.1:7788/` on the right (680 px), a second Chrome app
window showing a tmux mirror on the left (1000 px), and `ffmpeg -f x11grab` on
`:81`. Reset state first (`./scripts/killswitch.sh`, empty `state/vault`, remove
`state/events.jsonl`), then drive the tmux session and captions from a script so
step timings are reproducible.
