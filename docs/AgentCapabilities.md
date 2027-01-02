[← Agent Orbit](../README.md)　·　**English** / [简体中文](zh-CN/AgentCapabilities.md)

# What each integration supports

**Agent Orbit 3.2.0 · Build 38** · [Connect a service](Plans.md) · [Sources by provider](ProviderComparison.md) · [Task integration](Tasks.md)

One provider can have several clients. A plan may tell Orbit when a limit resets even when its chat app never reports a token count.

**Verified** means that specific reading was checked on a Mac with live data. Other entries describe implemented support based on code and test fixtures. **Estimated** means Orbit apportions changes in weekly quota. **Conditional** requires a particular event, control, or permission. A dash means there’s no reader for that source. Preview data never populates your account.

## Quotas and usage

| Client | Limits or balance | History | Input cache hits | Per task |
| --- | --- | --- | --- | --- |
| Codex | **Verified** weekly. Five-hour window where applicable, hidden for Pro | **Verified** local sessions and archives. Account days take precedence for longer periods | **Verified** local samples | **Verified** turn IDs |
| ChatGPT chat | Shares the Codex card | — | — | — |
| Claude desktop chat | Conditional. The test account returned no reading | Estimated from weekly usage and replies | — | Estimated |
| Claude Code, including retained desktop sessions | Claude desktop data | Saved replies | Cache reads and writes | Grouped by prompt |
| Gemini desktop chat | **Verified** five-hour and weekly | Estimated for confirmed plans | — | Estimated |
| Gemini CLI | — | Messages or model totals | When reported | — |
| Antigravity | Independent pools from local `language_server` Connect-RPC (no `agy` required) or signed-in `agy` | Gemini, Claude, and GPT model steps + deleted-session archive | When reported (`cache_read_tokens`) | Grouped by prompt |
| Grok Build | CLI or billing period | Turns, sessions, or inference logs | When reported | Final event or unique match |
| DeepSeek Harness | Only explicit desktop controls | **Verified** local history | **Verified** local samples | **Verified** recorded main tasks |
| DeepSeek API | Key returns a prepaid balance | **Verified** retained platform totals. New records via statements, responses, or relay | **Verified** imports with a breakdown | Request or explicit task ID |
| Kimi Code | Regional plan key, returned limits from five hours to a month | Local sessions | When reported | Main turn |
| Kimi Work | Connected subscription page. Moonshot balance separately | **Verified** completion records, plus embedded sessions | Embedded counts only | **Verified** when supplied |
| MiniMax Code / M Plan | Regional key or `mmx`, plan windows and wallet | Local databases, logs, snapshots | When reported | v2 turns |
| Zhipu ZCode / GLM | Mainland GLM or global Z.ai plan and balance. Separate MCP pool | Local logs and two Beijing calendar days of model totals | Local or reconciled plan counts | Main usage table |
| Qwen Code / Model Studio | Personal plan via CLI | Local assistant messages | When reported | Deduplicated replies |
| Doubao / Volcengine Ark | Subscription page or `arkcli` | Seven days of hourly personal Agent Plan totals only | — | — |
| Tencent CodeBuddy | — | Local sessions, possibly across models | Requires detailed records | Matched turns |
| WorkBuddy (Standalone) | WorkBuddy credits via personal access token | Local `~/.workbuddy` sessions | Requires detailed records | Matched turns |
| Hunyuan / TokenHub | Personal Tencent Cloud plan | Verified plan totals stay off the daily chart | Requires clear input accounting | — |
| Baidu Qianfan | Visible quota and period on a connected page | — | — | — |
| Hermes Agent | — | Local `~/.hermes/state.db` multi-model sessions + archive | When reported | Local turn activity |
| OpenClaw | — | Local `~/.openclaw` JSONL sessions + archive | When reported | Local turn activity |
| OpenCode | — | Local SQLite & legacy message logs + archive | When reported | Local turn activity |
| Cursor | — | Read-only local Cursor Agent transcripts + archive | When reported | Local turn activity |
| GitHub Copilot | — | Read-only `~/.copilot/session-state` logs + archive | When reported | Local turn activity |

A desktop or browser control can supply a single task total without providing a history. A countdown requires an explicit reset time. [Local usage](LocalUsage.md) explains how Orbit combines records and weights cache hits.

## Live rates

**tok/s** is new output over ten seconds divided by ten. It excludes input and cache reads. **tok/min** counts all new tokens over sixty seconds. Orbit clears each reading when the window expires. A client that writes usage only at completion produces a burst at the end. Historical bills, quota percentages, and task averages never supply live output.

[The rate reader](../Sources/OutputRate.swift) follows file changes and request events independently of the usage index. For a known ID it takes only the increase. When Harness and the relay lack a common ID, Orbit keeps the larger reading for the window. That can undercount independent concurrent requests.

## Alerts and live output

| Client | Completion | Failure | Approval | Question | Output measurement |
| --- | --- | --- | --- | --- | --- |
| Codex | Turn state | Turn state | Desktop | Local question and answer events | **Verified** output deltas |
| ChatGPT chat | End state where available | — | Desktop | — | — |
| Claude chat | Desktop state | — | Desktop | — | — |
| Claude Code | Final reply | Explicit error | Desktop | `AskUserQuestion` | Reply breakdown |
| Gemini chat | Desktop log | Desktop log | Desktop | — | — |
| Gemini CLI | — | — | — | — | Message breakdown |
| Antigravity | State or step | Explicit error | — | Tool prompt | Gemini steps |
| Grok Build | Turn state | Stop reason | Conditional | Conditional | — |
| DeepSeek Harness | Main log | Main log | Interaction event | Question event | Session breakdown |
| DeepSeek API | Opt-in alerts | Request error | Caller | Caller | Relay or labeled Claude Code calls |
| Kimi Code | Stop reason | Stop reason | Approval event | Question event | Newer wire events |
| Kimi Work | **Verified** desktop event | Desktop event | Conditional | Conditional | — |
| MiniMax Code | v2 database | v2 database | Conditional | Synchronized questions | Timestamped v2 records |
| ZCode | Turn state | Turn state | Conditional | Conditional | Matched usage |
| Qwen Code | Turn or checkpoint | Turn outcome | Explicit wait state | Matched tool | Assistant output |
| CodeBuddy / WorkBuddy | Local turn | Stop reason | Desktop | Matched question | Timestamped output |
| Other supported chats, including Doubao and Qianfan | Conditional | Conditional | Conditional | Conditional | — |

Desktop controls require Accessibility access. Browser observation ends on reload or close. A CLI needs a readable event or explicit reporting through [`orbit-task`](Tasks.md). Older Tencent databases may lack turns. Without a final session state, Antigravity can mistake an intermediate step for completion. Backfills and user cancellations stay silent.

## What was checked on a Mac

| Builds | Scope |
| --- | --- |
| 18 | A real Kimi Work completion matched the task log and usage view. Permission, question, and error cases used fixtures. DeepSeek Harness history and cache counts were checked locally. |
| 23–25 | DeepSeek totals and cache rates survived migration. With Google sign-in, closed-page refresh was unreliable. New and replayed records were tested in isolation. Platform web sync was removed in build 25. The edge dock showed ChatGPT Pro weekly limits and both Gemini Pro windows. |
| 26–27 | File-write notifications updated Codex output in the installed edge dock. Existing DeepSeek totals stayed unchanged. |
| 28–30 | Checked output in the notch, dock, and window. Large tasks exposed a single-file accounting issue. After the fix, parent and child input and output reconciled. A regression covers the full `960k tok/min` label. |
| 31–32 | Active-first sorting, temporary window return, daily heatmap cells, and separate [ranking sources](Rankings.md). |
| 33 (v3.1.0) | Independent Antigravity & standalone hot-install detection, 5th display mode (Floating Orb), 4 global themes (`Liquid Glass / Light / Dark / Warm`), Dribbble Bento Window layout, 3D Optical Glass Skyline & column-focus HeatMap, 120 Hz Dot Menu Bar glide, in-place desktop AX & CLI hook approvals, 16-service context tracking, deleted-session archives, and Hermes/OpenClaw/OpenCode/Cursor/Copilot/WorkBuddy local adapters (333 unit checks + 312 UI verification checks). |
| 34–38 (v3.2.0) | Project totals, API price comparisons, session timelines, usage alerts, the request inbox, Recap and Pulse Galaxy. Build 38 passed 429 functional checks and 706 UI assertions. The tables above identify which readings were checked on live clients. |

[Token tests](../Tests/TokenTests.swift) · [Local readers](../Tests/LocalUsageTests.swift) · [Plans](../Tests/PlanFetchTests.swift) · [CLI turns](../Tests/CodeTurnsTests.swift) · [Databases](../Tests/DatabaseTurnsTests.swift) · [Desktop controls](../Tests/ProviderWindowTests.swift) · [Browser events](../Tests/turns.mjs)

## Design references

The [Token Monitor revision reviewed for this release][catalog] informed seven features. Orbit implements them in Swift with its existing local records.

1. [Output and consumption][signals] have separate time windows. [Codex][codex-time], [Kimi][kimi-time], [Harness][dsh-time], and [ZCode][zcode-time] can expose request durations. Per-request throughput and a moving ten-second average answer different questions.
2. New [local task sources][buddy] include Claude Code, Antigravity, CodeBuddy, and WorkBuddy.
3. Remaining context requires capacity and consumption for the same turn. It expires after 30 minutes.
4. [Task details][sessions] load on demand and avoid adding subtasks or cached input twice.
5. The [menu bar][menu] supports automatic display, icon only, or up to three ordered readings. Approvals and questions take priority.
6. [MiniMax][mini], [Zhipu][zai], and [WorkBuddy][workbuddy] keep plan limits, cash, and credits separate.
7. [Daily spending][deep] may use a same-account balance decrease. A balance can’t establish historical token counts or cache rates. Reset times use source data, without [third-party forecasts][forecast].

[catalog]: https://github.com/Javis603/token-monitor/tree/c32323287a6262f8e1fddb60a7b855c8aee91baa
[signals]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/README.md#L345-L360
[sessions]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/README.md#L194-L196
[menu]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/README.md#L232
[forecast]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/README.md#L208
[deep]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/docs/providers/deepseek.md
[buddy]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/tencent_buddy.rs
[workbuddy]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/workbuddy/limits.js
[mini]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/minimax/limits.js
[zai]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/zai/limits.js
[codex-time]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/codex_timing.rs#L1-L6
[kimi-time]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/docs/providers/kimi.md#L43-L54
[dsh-time]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/dsh.rs#L17-L22
[zcode-time]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/zcode.rs#L451-L464
