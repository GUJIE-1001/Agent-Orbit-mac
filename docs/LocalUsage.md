[← Agent Orbit](../README.md)　·　**English** / [简体中文](zh-CN/LocalUsage.md)

# Token history and cache hits

Choose a service in **Token** and select **All time**. Once Orbit detects a supported client, it can read existing records without an API key or a new task. Changing the source for quota checks leaves local history enabled. To stop reading it, disable the service.

A shared directory can cover several accounts. Deleted logs, activity on other devices, and replies with no usage fields can leave gaps. Check the account, date range, and source before comparing totals.

## What the numbers mean

- **Cache hit rate** is the number of input tokens served from cache divided by all input tokens with cache data. If one request hits 90 of 100 tokens and another hits 0 of 900, the combined rate is 9%. Separate cache writes count as misses. Output and requests without a breakdown stay out of the denominator.
- **Input and output** appear when the source provides a split. Cached input and reasoning tokens may already be included in the totals.
- **Task average** divides the whole task’s tokens by elapsed seconds, including tool calls and idle time. It can differ substantially from [live output speed](AgentCapabilities.md#live-rates). Estimates based on plan percentages have no measured output speed.
- **A dash** means the source didn’t provide enough information. A measured zero is different.

## OpenAI, Claude, and Google

| Client | Where Orbit looks | How it counts |
| --- | --- | --- |
| Codex | `~/.codex/sessions` and `~/.codex/archived_sessions`, including compressed archives | Differences between cumulative totals. A standalone usage event counts once, even if a later total catches up. |
| Claude Code | `~/.claude/projects`, `~/.claude/transcripts` and matching directories inside desktop `local-agent-mode-sessions` and `claude-code-sessions` | Combines streaming updates and copies of the same reply. Input includes uncached tokens, cache reads and writes, including writes split by lifetime. Explicit DeepSeek calls go to DeepSeek when enabled. |
| Gemini CLI | Per-project `chats` under `~/.gemini/tmp` | Reads JSON or JSONL messages with `tokens` or `usageMetadata`, falling back to model summaries. For a UUID and a `session-` copy, uses the newest nonempty file. Checks cache, tools, and reasoning against the reported total. |
| Antigravity | Step logs under `~/.gemini/antigravity/brain` | Groups Gemini steps by prompt, counts each step once, and includes cache reads in input. |

**Codex account vs. this Mac.** Today and individual tasks use local time and local turn IDs. Longer periods prefer the account’s daily buckets, and the lifetime total comes from the profile. The latest bucket can lag behind today. Orbit never adds local activity to the account total. The two sources can disagree, and the cause of every discrepancy is not known. Cache rates use measured local input for the selected dates because the account data lacks a split. After switching accounts, refresh ChatGPT and reopen history.

### Estimates for desktop chats

Orbit uses changes in weekly quota for regular Claude and Gemini replies. These project assumptions are **not provider token limits**. Five-hour readings never enter this calculation. A reset, rounding, late updates, activity on another device, or overlapping tasks can affect attribution.

| Client | Weekly reference used for conversion |
| --- | --- |
| Claude | Pro 818M · Max 4.09B (both tiers) · Ultra 8.08B |
| Gemini | Pro 258M · Ultra 5× 1.291B · Ultra 20× 5.164B |

For Claude, the first reading establishes a baseline. Later increases are matched to replies detected through Accessibility. Because [Claude and Claude Code share usage limits](https://support.claude.com/en/articles/11647753-how-do-usage-and-length-limits-work), Orbit first subtracts measured Code usage for the interval, then splits the remainder among chat replies. Code counts stay intact. Free, Team, Enterprise, and unrecognized plans contribute only measured Code usage.

For [Gemini](https://support.google.com/gemini/answer/16275805?hl=en), the first reading spreads this week’s usage across matching chats. Later increases are shared among new replies. Additional replies at the same percentage can redistribute the latest increment without changing the weekly total. Orbit uses task start time where possible and the reading time otherwise. Historical entries retain the original factor. [Verify the Ultra tier](Gemini.md#check-your-ultra-tier) if needed.

Gemini totals include regular chats, CLI, and Antigravity. Switching the card to Antigravity isolates today’s local Antigravity activity on that card only. Tasks stay separate.

## Other clients

| Client | Location and counting rules |
| --- | --- |
| [Grok Build](https://github.com/xai-org/grok-build/blob/main/crates/codegen/xai-grok-shell/src/session/usage_file.rs) | `~/.grok/sessions` and `~/.grok/agent-host/sessions`. Uses per-turn `usage.json` and adds only an uncovered session remainder. Falls back to completed turns in `updates.jsonl`, then `~/.grok/logs/unified.jsonl`. |
| [Kimi Code](https://github.com/MoonshotAI/kimi-code/blob/main/docs/en/configuration/data-locations.md) | `~/.kimi-code/sessions` and `~/.kimi/sessions`. Reads `usage.record` and older `StatusUpdate` events in `wire.jsonl`, including cache reads and writes. |
| Kimi Work | `~/Library/Application Support/kimi-desktop/daimon-share/daimon/runtime/kimi-code/home/sessions` and `~/Library/Logs/kimi-desktop/main.log`. Keeps the larger hourly total, then includes separate Kimi Code records. A task total alone can’t establish cache hits. |
| [Qwen Code](https://github.com/QwenLM/qwen-code/blob/main/docs/users/features/commands.md) | `~/.qwen/projects/*/chats/*.jsonl`. Uses assistant `usageMetadata` and prefers the reported total to avoid counting reasoning twice. |
| [MiniMax Code](https://github.com/MiniMax-AI/minimax-code/blob/main/packages/local-runtime-v2/src/infra/db/schema/usage.ts) | `v2` under `~/.minimax` or `~/.mavis`, including profile suffixes. Tries `usage-state.sqlite` before `runtime-state.sqlite`. Deduplicates snapshots by message, includes separate advisor calls, and keeps the larger of database and log totals per profile. |
| [ZCode](https://zcode.z.ai/cn/docs/usage-stats) | `~/.zcode/cli/db/db.sqlite`, then `~/.zcode/projects`. Supports both `model_usage` formats. Hourly plan cache figures must match the model total for that hour. |
| [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness/blob/master/packages/llm/token-meter/src/usage-projection.ts) | `~/.dsh/sessions` and `~/.dsh/storages/session_projcache/sessions`. Reads plain and Zstd logs. Keeps the last valid correction for each step, counts explicit retries separately, and uses a snapshot only if it covers more usage. |
| CodeBuddy | `~/.codebuddy/projects`, then `~/Library/Application Support/CodeBuddyExtension/Logs`. Counts completed messages, function calls, or IDE usage records by stable request ID when available. |
| WorkBuddy | Combines projects under `~/.workbuddy` and `~/.workbuddy-ai`. Falls back to `workbuddy.db` session totals grouped by update time, without an input or cache breakdown. |

Tencent includes both local clients and may include other models. TokenHub and Hunyuan plan totals stay out of daily charts. See [plan sources](Plans.md) for Doubao and Baidu.

DeepSeek combines Harness, the relay, imports, explicitly labeled Claude Code calls, and retained daily totals. See [reconciliation](DeepSeek.md#how-records-are-merged). Branch usage starts after the last inherited `session/end-seed`, or at `seedLength` in older logs. Branches with ambiguous boundaries or missing sequence numbers, branch snapshots, and subagents are skipped. Valid branch usage affects totals only.

## Coverage and storage

Custom paths require the app to inherit `GROK_HOME`, `KIMI_CODE_HOME`, `MINIMAX_DATA_DIR`, `MAVIS_DATA_DIR`, or `DSH_HOME`. Apps launched from Finder usually don’t see variables set in a terminal.

Orbit reads files and read-only databases in the background. The usage index stores counts and identifiers for reconciliation, without conversation text. Large logs may be read only near the end. Truncated files and format changes can leave gaps. Without shared IDs, identical records can merge, overlapping sources can hide distinct requests, and a request that settles in two different time buckets can appear twice.
