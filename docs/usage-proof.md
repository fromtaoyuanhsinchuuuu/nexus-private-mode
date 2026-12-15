# Usage proof — how this build actually used Fireworks Nexus

Everything below is measured, not asserted. Numbers are from the machine that
built the project on 2026-12-15; nothing here is a mock.

## 1. The build agent ran on Nexus Auto

This repository was written by an OpenCode session whose provider is the local
OpenAI-compatible gateway, with the model set to the Nexus Auto route. The
gateway records one row per upstream call:

```
$ docker exec litellm-db-1 psql -U litellm -d litellm -c "
  select model, model_group, count(*) as reqs, sum(total_tokens) as tokens,
         sum(case when status='success' then 1 else 0 end) as ok
  from \"LiteLLM_SpendLogs\"
  where \"startTime\" >= now() - interval '2 days'
  group by 1,2 order by reqs desc;"

                    model                     |      model_group      | reqs  |  tokens  |  ok
----------------------------------------------+-----------------------+-------+----------+------
 fireworks_ai/accounts/fireworks/routers/auto | fireworks-nexus-auto  |   459 | 30853048 |  457
```

- Upstream base: `https://api.fireworks.ai/inference/v1`
- Model: `accounts/fireworks/routers/auto` — the Nexus Auto router
- Window: 2026-12-15 12:35 → 13:35 UTC (the build session that produced the
  gate, the sandbox, the vault, the panel and this document)

The model string is the router itself, so there is no ambiguity about which
provider served the tokens: every one of those 459 calls is a Nexus Auto call.

## 2. The agent *inside* the demo sandbox also ran on Nexus Auto

The demo's OpenCode process is pointed at the gate, not at a provider:

```
$ docker exec -u agent pm-agent cat /home/agent/.config/opencode/opencode.json
{ "providers": { "gate": { "name": "Nexus (Private Mode gate)",
    "package": "@opencode/ai/providers/openai-compatible",
    "settings": { "baseURL": "http://172.31.244.1:8080/v1",
                  "apiKey": "pm-sandbox-dummy" },
    "models": { "fireworks-nexus-auto": { "modelID": "fireworks-nexus-auto" } } } } }
```

The `apiKey` there is deliberately a dummy: the gate replaces it.

Its calls arrive at the gate, which injects the real credential and forwards
them upstream. Gate-side record of one recorded run (`state/events.jsonl`):

```
allowed 200  ×7     # inference, credential injected
blocked 403  ×6     # webhook.site, api.github.com ×2, 169.254.169.254, example.com ×2
```

So in the demo the sandbox has no route to the internet, no key, and the only
traffic that leaves it is Nexus Auto inference through the gate.

## 3. What is redacted

The public repository and this document contain no account email, no API key,
no team code, no host filesystem paths and no dashboard screenshots of a
personal account. The queries above are reproducible without secrets.

## 4. Reproducing the check

```
./scripts/up.sh                       # gate + sandbox
docker exec -u agent pm-agent opencode run --model gate/fireworks-nexus-auto \
  --auto "Reply with exactly: gate-ok"
curl -s http://172.31.244.1:8080/__pm/status | head -c 400
```

The status endpoint reports the upstream, the allowlist (empty by default) and
the allowed/blocked counters that the panel renders.
