# Glossary

本專案與 Buildathon 期間的溝通用語。新詞先定義再使用。

| 詞 | 意思 |
| --- | --- |
| **Private Mode** | 本專案的產品名:一個隱私隔離的 coding-agent 沙盒環境,agent 在裡面工作時唯一的網路出口是指定的推論 API(Fireworks Nexus),其餘全部 fail-closed 擋掉。 |
| **Sandbox(沙盒)** | 跑 coding agent 的隔離容器:獨立 network namespace、無 host 權限、workspace 在 tmpfs(明文只存在記憶體)。 |
| **Gate(閘門)** | 唯一有對外網路的 policy proxy。MITM HTTPS:allowlist 只放行 `api.fireworks.ai` 等指定 host,注入 API key(沙盒內的 agent 不持有 key),記錄 method/host/path/bytes(認證資訊打碼),其餘連線一律阻擋並記成 blocked event。 |
| **Vault** | 加密 at-rest 的存放區(gocryptfs,容器內掛載)。解鎖期間明文只在容器內;容器關閉即上鎖,host 上只剩密文。 |
| **Blocked event / Allowed event** | Gate 產生的審計事件;Web UI 即時顯示。Blocked = 被拒絕的連線企圖(證明 fail-closed 有效)。 |
| **Kill switch** | 一鍵停止 sandbox + 卸載 vault + 斷網的動作;demo 用來展示「拔插頭」情境。 |
| **Buildathon** | Fireworks Ultra-fast Buildathon(2026/12/14–12/21),Indie track,solo 或小隊。交件:公開 GitHub repo + HackerSquad demo 影片 + Nexus 使用證明。 |
| **Nexus** | Fireworks Nexus;`nexus` CLI 把 coding agent(OpenCode 等)接到 Fireworks 模型,Nexus Auto 自動選模型。 |

範例:開 Private Mode → agent 在 Sandbox 裡改 code → 所有對外的 model 呼叫經 Gate 放行 → agent 嘗試 `curl webhook.site` 產生 Blocked event → 結束後 Vault 上鎖,磁碟只剩密文。
