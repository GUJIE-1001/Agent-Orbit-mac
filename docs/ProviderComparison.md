[← Agent Orbit](../README.md)　·　**English** / [简体中文](zh-CN/ProviderComparison.md)

# Where each provider’s data comes from

[Feature matrix](AgentCapabilities.md) · [Connection guide](Plans.md) · [Local file locations](LocalUsage.md)

The reference links below point to [a pinned revision of Token Monitor][catalog]. Agent Orbit uses its own Swift readers, signed-in command-line tools, and accounts you connect. You don’t need to run another monitoring service. Which fields appear depends on the client version, region, account, and plan.

| Provider | Reference implementation | What Orbit reads and where coverage ends |
| --- | --- | --- |
| OpenAI | [Sessions and archives][codex] · [Account and CLI limits][codex-plan] | Deduplicates active and archived files, reconciles cumulative deltas, and prefers account days for history. Cache hits come from local samples. Regular ChatGPT messages may have no token counts. |
| Claude | [Claude Code and desktop history][claude] | Merges streaming copies and reads cache writes by lifetime. Desktop chats need weekly quota readings and matching replies. |
| Google | [Gemini CLI][gemini] · [Web limits][gemini-plan] · [Antigravity][agy] | Resolves duplicate UUIDs and prefers message counts over model summaries. Chat estimates and Antigravity limits are separate. Deleted CLI history can’t be recovered from quota readings. |
| Grok | [Build logs][grok] · [Billing and CLI][grok-plan] | Fills gaps in per-turn records with session totals and reads older billing windows. Build logs may omit chat or other devices. Orbit doesn’t extract browser credentials. |
| DeepSeek | [Harness][dsh] · [Balance and web tool fees][deep-plan] | Reconciles corrections, retries, known branch additions, imports, relay calls, labeled Claude Code traffic, and [retained daily totals](DeepSeek.md#legacy-records). A key returns only the balance. Platform web sync ended in build 25. |
| Kimi | [Code and Work][kimi] · [Plan limits][kimi-plan] | Includes embedded Work sessions and older event formats. Weekly breakdowns take precedence over overlapping monthly items. A Work task total alone can’t reveal cache hits. |
| MiniMax | [Runtime and sessions][mini] · [Plans and balances][mini-plan] | Compares deduplicated logs with the database per profile. Supports regional M Plans, wallet data, and signed-in `mmx`. Excludes speech and video pools from text limits. |
| Zhipu | [ZCode][zcode] · [GLM, MCP, and balance][zai] | Reconciles two Beijing calendar days against model totals. Keeps MCP and credits separate. Personal accounts only. No automatic extraction of ZCode credentials. |
| Qwen | [CLI][qwen] · [Model Studio][alibaba] | Reads assistant usage once, including reasoning. Tries Token Plan and Coding Plan before mainland personal quota. No team roster or console cookies. |
| Doubao | [Ark CLI][ark] · [Platform API][ark-plan] | Uses `arkcli` for personal subscriptions. Agent Plan can supply seven days of hourly tokens. Coding Plan and the Doubao membership page supply limits only. |
| Tencent | [CodeBuddy and WorkBuddy][buddy] · [WorkBuddy credits][buddy-plan] | Groups client logs under Tencent, even if other models ran. [TokenHub](https://cloud.tencent.com/document/api/1823/140967) plan totals stay out of daily charts. WorkBuddy personal credits remain separate from money. |
| Baidu | [Provider catalog][catalog] | The reviewed revision had no dedicated Qianfan reader. Orbit reads explicit limits from a connected page while it stays open. It has no account history or cache feed. |

## Comparing readings

[Live output](../Sources/OutputRate.swift) counts timestamped output over ten seconds. Consumption covers all tokens in the last minute. The [task log](../Sources/TaskList.swift) divides total tokens by elapsed time, including tools and waiting. Cache hit rates use only measured input.

The [token](../Tests/TokenTests.swift), [log](../Tests/LocalUsageTests.swift), [branch](../Tests/DatabaseTurnsTests.swift), and [plan](../Tests/PlanFetchTests.swift) fixtures exercise known formats and reconciliation. They don’t establish live access for every region or plan.

[codex]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/codex.rs
[codex-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/codex/limits.js
[claude]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/docs/providers/claude.md
[gemini]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/gemini.rs
[gemini-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/gemini/limits.js
[agy]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/docs/providers/antigravity.md
[grok]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/grok.rs
[grok-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/grok/limits.js
[dsh]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/dsh.rs
[deep-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/docs/providers/deepseek.md
[kimi]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/docs/providers/kimi.md
[kimi-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/kimi/limits.js
[mini]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/mcode.rs
[mini-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/minimax/limits.js
[zcode]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/zcode.rs
[zai]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/zai/limits.js
[qwen]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/qwen.rs
[alibaba]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/alibaba/cli.js
[ark]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/volcengine/arkcli.js
[ark-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/volcengine/limits.js
[buddy]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/engine/crates/tm-core/src/sessions/tencent_buddy.rs
[buddy-plan]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/workbuddy/limits.js
[catalog]: https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/README.md
