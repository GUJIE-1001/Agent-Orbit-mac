[← Agent Orbit](../README.md)　·　**English** / [简体中文](zh-CN/DeepSeek.md)

# DeepSeek usage, balance, and cache hits

Open **Token → DeepSeek → All time** for the combined total. If you use DeepSeek Harness, Orbit reads [existing sessions](LocalUsage.md) on your Mac as soon as the service is enabled. You can leave the API key field empty.

For other sources, open **Overview → + → DeepSeek** and select **Plan / API**. Changing the quota source leaves the combined history intact.

| What you use | What Orbit can track | What to set up |
| --- | --- | --- |
| DeepSeek Harness | Retained and new usage, reported cache hits, and main tasks | Keep local session files |
| Claude Code with DeepSeek | Calls labeled with a `deepseek-` model and input/output counts | Enable DeepSeek and keep Code logs |
| Another API client | New calls that include usage in their responses | [Enable the relay](#track-new-api-calls) or [import responses](#import-api-responses) |
| Another device or missing local logs | Dates and fields included in a usage export | [Import a statement](#import-a-statement) |
| An API key alone | Available balance and changes observed today | [Check your balance](#check-your-balance) |

## Legacy records

Build 25 retired in-app platform login and browser billing sync. Earlier builds could read some history while the dashboard was open, but background updates after closing it were unreliable. Saved daily totals remain readable under the original billing date. They cannot reconstruct hourly activity or individual tasks.

[Chrome companion 1.4.4](Gemini.md#update-an-existing-installation) no longer requests access to the DeepSeek Platform site. The separate [chat tab alerts](Tasks.md#desktop-and-browser-alerts) feature observes a conversation you authorize. It has no access to API billing history.

## How records are merged

Orbit counts each response ID once. Harness usage is grouped by settlement hour, while a task log entry covers the entire turn. Without a shared ID, Orbit keeps the larger of the Harness and API totals for each hour. It then compares that result with any matching statement or saved daily total and takes the larger amount. Identifiable calls to other models through Harness are accounted for separately within the same service.

Independent calls in one time bucket can be undercounted. A single call that settles in different buckets across two sources can appear twice. Records from different accounts may be combined.

## Check your balance

Add your key under **Edit key** and refresh. Orbit stores it in macOS Keychain and uses it for the [balance endpoint](https://api-docs.deepseek.com/api/get-user-balance/). The available balance already includes deposits and valid promotional credit. Prepaid balances have no reset countdown. A five-hour or weekly limit requires an explicit [desktop reading](Plans.md#desktop-quotas).

The first reading sets a baseline. Orbit estimates spending from subsequent decreases in the same currency for the same key on the same local calendar day. A top-up never counts as spending. Expiring credit, activity elsewhere, and deposits between checks can skew this estimate. The provider’s statement is authoritative. A change in balance alone tells you nothing about token counts or cache hits.

## Import a statement

1. Export the entire date range you need from [DeepSeek Platform](https://platform.deepseek.com/usage). Click **Import** and select the original ZIP or its `amount-*.csv` file. A `cost-*.csv` file contains prices only.
2. Review totals across all models and keys in the file. The details show input, output, cache hits, misses, and hit rate when available.
3. **Each statement replaces the previous statement.** For several months, export them together. Imports and local activity outside the statement’s coverage can still contribute to the total.

The UTF-8 table needs `type`, `amount`, `start_time_iso`, and `end_time_iso`. Older `utc_date` exports also work. A ZIP should contain one usage table and optionally a cost table at its root. The archive and extracted table each have a 32 MiB limit.

Hourly records use local time. Daily totals keep the billing date. Today’s total can include a daily record without inventing hourly readings. Mixed exports are grouped by day, with daily totals taking precedence.

## Track new API calls

Try your existing local logs first. In Claude Code, a model alias can obscure the provider. Recognized DeepSeek calls move into the DeepSeek total while their tasks stay in Claude Code. With DeepSeek disabled, usage stays with Claude Code.

To use the optional local relay with another client on this Mac, follow these steps.

1. Click **Start relay** in Orbit. **Wait for Orbit to confirm the local address.** If the port is busy or startup fails, leave the official endpoint in place.
2. Change your client’s base URL using the table. Continue using the client’s own key. The relay never inserts a key from Keychain.
3. After the response finishes, check the service details for token and cache counts.
4. **Restore the official endpoint before stopping the relay or quitting Orbit.** Stopping interrupts active requests. Never send a key to a local port unless Orbit confirms it is listening there.

| Protocol | Local base URL | Restore this URL |
| --- | --- | --- |
| OpenAI Chat Completions or Responses | `http://127.0.0.1:48921/v1` | `https://api.deepseek.com` |
| Anthropic Messages | `http://127.0.0.1:48921/anthropic` | `https://api.deepseek.com/anthropic` |

Use the relay only on a trusted Mac. It listens over HTTP on `127.0.0.1`, forwards to `https://api.deepseek.com`, and rejects redirects. Requests, keys, and replies pass through memory. The usage store keeps a digest of the response ID, time, and counts. All clients and keys using this relay contribute to the total, even if the balance belongs to another account.

The relay handles JSON, streaming SSE, and model listings. It accepts up to eight connections and uncompressed HTTP/1.1 JSON requests with `Content-Length` up to 32 MiB. Browser cross-origin calls, chunked requests, WebSockets, and uploads are unsupported. Interrupted calls, missing final usage, and an SSE line or nonstreaming response over 16 MiB can leave a gap.

## Request and task alerts

For **one request per task**, enable completion alerts when starting the relay, or set `X-Agent-Orbit-Task: single` on a generation request. Alerts are off by default. To change the setting, stop the relay safely before restarting. Listing models never triggers an alert.

For **multiple requests per task**, use the [local task interface](Tasks.md#report-events-from-your-own-client). Send `running` for `deepseek` with a fresh ID. Put the same ID in `X-Agent-Orbit-Task` on every request. Send `permission` or `question` when needed, then `running` to resume. After all requests finish, send `done`, `failed`, or `cancelled`.

Orbit strips the header before forwarding. Reserve `single` for one-off requests. Within a group, responses are deduplicated by ID. Missing tags, partial usage, an unfinished call, or a relay restart can prevent a complete total. A precise final count supplied by the caller takes precedence.

## Import API responses

Select a JSON object, JSON array, or JSONL file up to 32 MiB. Keep only the response ID, timestamp, and usage. This fictional response contains 1,120 tokens with an 80% cache hit rate.

```json
{"id":"demo-chat-001","created":1798761600,"usage":{"prompt_tokens":1000,"completion_tokens":120,"total_tokens":1120,"prompt_cache_hit_tokens":800,"prompt_cache_miss_tokens":200}}
```

The same ID counts once across imports, relay calls, and recognized Claude Code records. Rewritten IDs may defeat matching. Choose a date range that includes the response timestamp.

## Cache accounting

Orbit divides total input hits by hits plus misses. Output stays out of the denominator. A response without cache fields contributes only to overall usage. A dash means no measurable sample.

- [Chat Completions](https://api-docs.deepseek.com/api/create-chat-completion/) uses `prompt_cache_hit_tokens` and `prompt_cache_miss_tokens` or `prompt_tokens_details.cached_tokens`.
- [Responses](https://api-docs.deepseek.com/guides/responses_api/) uses `input_tokens` and `input_tokens_details.cached_tokens`.
- [Anthropic Messages](https://api-docs.deepseek.com/guides/anthropic_api/) includes regular input, cache reads, and writes. Streaming calls use the final usage snapshot.

## Clear stored data

Statements, imported responses, and relay counts live in `~/Library/Application Support/Agent Island/usage-v3.sqlite`. **Confirming Clear permanently removes these records and legacy daily totals.** External files, Harness and Claude Code logs, and Keychain entries remain. Local usage can still appear after clearing. Delete the key separately in key management. Disabling the service removes its task history.
