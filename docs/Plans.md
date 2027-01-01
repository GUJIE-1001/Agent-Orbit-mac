[← Agent Orbit](../README.md)　·　**English** / [简体中文](zh-CN/Plans.md)

# Connect a service and check your limits

Click **+** in Overview or open service management in Settings. Choose a provider and a source, then click refresh. Orbit shows the available quota, remaining percentage, and next reset when the source reports them. Pin a service to the notch to follow its most constrained primary limit.

Start with the product you actually pay for. A Doubao membership uses a subscription page. A Volcengine Ark Agent Plan uses **Plan / API**. They have separate quotas.

## Which services appear

Orbit checks running and installed apps and looks for dedicated command-line tools in common locations. A browser, generic cloud tool, or leftover file alone won’t add a card. You can connect an API account, authorize a page, or import records manually. Opening the service catalog doesn’t connect every provider.

Active tasks come first, then running clients, then services with history. Each group is sorted by recent activity. Quit an app and its records stay available. Independent CLI, web, and API work can keep running. Drag, scroll, or swipe across the cards to see more. Orbit keeps the cards still while you browse and restores the current top three when you reopen Overview.

Local history and [task alerts](Tasks.md) continue when you switch quota sources. To stop monitoring, disable the service. You can hide an unconnected client separately.

## Built-in clients

| Client | Limits and usage |
| --- | --- |
| ChatGPT / Codex | Uses the signed-in Codex windows. Pro hides the five-hour figure in Overview. Longer ranges prefer account days. Today, tasks, and measured cache samples come from this Mac. |
| Claude | Reads desktop quota data when available. Some accounts expose only a plan name. Weekly chat estimates subtract measured Code activity in the same interval. |
| Gemini | Uses desktop limits or [Chrome sync](Gemini.md). Antigravity queries `agy` separately. Charts combine chat estimates, CLI, and Antigravity records. |

## Desktop quotas

With Accessibility enabled, open the client’s own plan or usage screen. Orbit looks at supported buttons, progress bars, and status controls. A valid reading needs a period, a percentage, and an indication of whether it means used or remaining. Balances need a currency. Orbit skips chat text and input fields.

Local mode uses these readings automatically. Plan/API mode can fall back to them when a key or CLI is missing. Readings stay in memory and expire after five minutes without confirmation. Orbit keeps different accounts and windows separate. [Token history](LocalUsage.md) remains available when the quota is unknown.

## Plans and APIs

For CLI sources, install the provider’s client and sign in with the intended default account first. The commands below let you check the same read-only sources. Orbit never signs you up or buys a plan.

| Provider | Setup and available readings |
| --- | --- |
| [DeepSeek](DeepSeek.md) | A key returns a prepaid balance with no reset. Harness and recognized Claude Code records, statements, responses, relay calls, and saved daily totals feed usage independently. |
| [Grok](https://docs.grok.com/grok/faq) | Sign in to Grok Build and check `grok usage --json`. Orbit can try [billing data](https://github.com/xai-org/grok-build/blob/main/crates/codegen/xai-grok-shell/src/extensions/billing.rs) if needed. A known period end enables a countdown. |
| [Kimi](https://www.kimi.com/code/docs/kimi-code/membership.html) | Select Kimi Code or Moonshot API and a region. Code can return [five-hour, daily, weekly, and monthly limits](https://github.com/MoonshotAI/kimi-code/blob/main/packages/account/src/managed-usage.ts). Monthly totals already include Code. API balances use [CNY](https://platform.kimi.com/docs/api/balance) or [USD](https://platform.kimi.ai/docs/api/balance). |
| [MiniMax](https://platform.minimax.cn/docs/m-plan/usage-rules) | Use a regional key or `mmx quota show --output json`. Available fields include five-hour and weekly windows, wallet balance, and daily spending. Re-save a legacy key with its region to enable wallet checks. |
| [Zhipu GLM](https://zcode.z.ai/cn/docs/usage-stats) | Select BigModel in mainland China or Z.ai internationally. Model limits, balances, and MCP tool pools are separate. Mainland plans may include today’s and yesterday’s model usage in Beijing time. |
| [Qwen / Model Studio](https://help.aliyun.com/zh/model-studio/cli/usage-quota) | Check `bl usage token-plan --output json`, then `bl usage coding-plan --output json`. If neither works, the mainland CLI can try personal quota. Orbit shows one plan. |
| [Doubao / Volcengine Ark](https://github.com/volcengine/ark-cli/blob/main/skills/arkcli-usage/references/arkcli-usage-plan.md) | Check `arkcli usage plan --format json`. Personal Agent Plan includes AFP limits and [seven days of hourly tokens](https://github.com/volcengine/ark-cli/blob/main/skills/arkcli-usage/references/arkcli-usage-plan-details.md) inside and outside the plan. Image counts and failed rows are excluded. Coding Plan supplies limits only. |
| [Tencent / Hunyuan](https://cloud.tencent.com/document/api/1823/140967) | Check `tccli tokenhub DescribeTokenPlanPersonalPackage --ProductType personal --output json`. Orbit checks Hunyuan only when there’s explicitly no general plan. Incompatible billing periods suppress the countdown. Plan totals stay out of daily charts. |
| [Baidu Qianfan](https://cloud.baidu.com/product/codingplan) | Use a subscription page showing an explicit limit and period. It supplies no account history or cache breakdown. |

**Tencent clients.** CodeBuddy and WorkBuddy logs can include other models. To check [personal WorkBuddy credits](https://www.codebuddy.cn/docs/workbuddy/Usage) instead of TokenHub, add a personal access token for the correct region. Replace expired tokens or delete the token to return to `tccli`. Valid but exhausted packages remain in the denominator. Credit balances stay separate from cash. Enterprise credits and app login credentials are unsupported.

## Daily spending

Orbit uses one key and region per service. It prefers a reported daily cash total, then a change in cumulative spending, then a same-day balance drop for the same key and currency. It displays no amount without a valid reading and never adds competing sources together.

- [MiniMax](https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/minimax/limits.js) can return a corrected daily cash total. [Zhipu](https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/zai/limits.js) can expose cumulative spending.
- [DeepSeek](DeepSeek.md#check-your-balance) and Moonshot use balance changes. Earlier spending, top-ups, expiring credits, and activity on other devices can affect the estimate. Check the provider’s statement for billing.
- Orbit reuses quota refreshes. Preferences retain the last reading, time, currency, daily spending, and a credential digest. Changing the key or disabling the service clears the baseline.

## Connections and privacy

Confirm the region and host before saving a key. Keys and regions stay in macOS Keychain. Disabling a service stops checks but keeps its key. To remove it, use the delete action in key management.

Orbit uses HTTPS with the selected host, rejects redirects, skips cross-region retries, and discards raw responses. [WorkBuddy](https://github.com/Javis603/token-monitor/blob/c32323287a6262f8e1fddb60a7b855c8aee91baa/src/shared/providers/workbuddy/limits.js) uses a read-only POST. Other key-based checks use GET. [Zhipu personal limits](https://github.com/zai-org/zai-coding-plugins/blob/main/plugins/glm-plan-usage/skills/usage-query-skill/scripts/query-usage.mjs) and [model details](https://github.com/cshdotcom/zcode-custom-api/blob/main/docs/bigmodel-coding-plan-usage-quota.md) have separate queries. Only explicit hourly cache counts contribute to hit rates. Credit percentages never become token counts.

| Service | Hosts |
| --- | --- |
| Kimi Code | `api.kimi.com`, `api.kimi.ai` |
| Moonshot | `api.moonshot.cn`, `api.moonshot.ai` |
| MiniMax | `api.minimaxi.com`, `api.minimax.io`, legacy `api.minimax.cn` |
| GLM | `open.bigmodel.cn`, `api.z.ai` |
| WorkBuddy | `copilot.tencent.com`, `www.workbuddy.ai` |
| DeepSeek | `api.deepseek.com` |

Each CLI uses its own login. Orbit passes no Keychain keys to it. Apps opened from Finder don’t load terminal startup files. Use default profiles and common locations such as `/opt/homebrew/bin`, `/usr/local/bin`, or `~/.local/bin`. Orbit stops reading on timeout or output above 1 MiB.

## Subscription pages

1. Install the [Chrome companion](Gemini.md) and select **Web plan** for the service.
2. Open the signed-in usage page for [Grok](https://docs.grok.com/grok/faq), [Kimi](https://www.kimi.com/help/membership/membership-overview), [Qwen](https://terms.alicdn.com/legal-agreement/terms/c_end_product_protocol/20260728154300619/20260728154300619.html), [Doubao](https://lf9-cdn-tos.draftstatic.com/obj/ies-hotsoon-draft/grace_legal/doubao_member_copywrite_for_ai.html), or [Baidu Qianfan](https://cloud.baidu.com/product/codingplan).
3. Click the extension on that page, leave it open, and refresh in Orbit. Reconnect after navigation, reload, or restarting Chrome. Chat alerts require a separate confirmation.

The extension reads visible text on that page only. It needs an explicit period and direction, such as “12 of 60 requests used this week.” A chart with no text may be unreadable. A date without a time can’t supply a countdown. Some short windows appear only after you hit the limit. Rolling limits can refill incrementally. The next reset may restore only part of the allowance.

A dash means no valid reading. Check sign-in, authorization, plan expiry, connectivity, and client version. [Coverage varies by account](AgentCapabilities.md).
