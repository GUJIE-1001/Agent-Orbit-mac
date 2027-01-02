[← Agent Orbit](../README.md)　·　**English** / [简体中文](zh-CN/Development.md)

# Build and test Agent Orbit

Run these commands from the repository root on a Mac with Apple’s Command Line Tools installed. The target is `arm64-apple-macosx14.0`. Generated files, module caches, and captures stay under `build/`.

```sh
bash test.sh
bash verify.sh
bash build.sh
```

The app archive is `build/Agent-Orbit.zip`. The scripts sign locally without Apple notarization. Recheck Accessibility permissions if you replace a previously authorized build. The bundle identifier, preferences, usage cache, Chrome extension identity, and bridge directory retain the original Agent Island names for upgrade compatibility.

## Source map

| Path | Responsibility |
| --- | --- |
| [Sources/main.swift](../Sources/main.swift) · [Controller.swift](../Sources/Controller.swift) | App entry point, panel state, active client, timers, and alert queue |
| [Sources/Presentation.swift](../Sources/Presentation.swift) · [Panel.swift](../Sources/Panel.swift) | Five display modes, tiered menu-bar gesture drawer, temporary workspace window, and animations |
| [Sources/FloatingOrb.swift](../Sources/FloatingOrb.swift) | Draggable Floating Orb mode with black-hole shader core, dynamic orbital arc, quota ring, and telemetry pill |
| [Sources/EdgeDock.swift](../Sources/EdgeDock.swift) · [EdgeSummary.swift](../Sources/EdgeSummary.swift) | Edge Dock geometry, G3 smooth fillets, idle peek easter egg, and service summaries |
| [Sources/Workspace.swift](../Sources/Workspace.swift) · [WorkspaceHome.swift](../Sources/WorkspaceHome.swift) · [WorkspaceDetail.swift](../Sources/WorkspaceDetail.swift) | Standalone Bento dashboard (14 pt Laws of UX grid), Mac Memory header pill, stacked activity bar, and detail views |
| [Sources/OrbitGlass.swift](../Sources/OrbitGlass.swift) | Four-layer Liquid Glass renderer and 4 global appearance themes (Liquid Glass, Light, Dark, Warm) |
| [Sources/IslandView.swift](../Sources/IslandView.swift) · [TaskList.swift](../Sources/TaskList.swift) · [TaskDetail.swift](../Sources/TaskDetail.swift) | Retina drawing, hit testing, partial redraws, task rows, and turn breakdown view |
| [Sources/Permission.swift](../Sources/Permission.swift) · [SignalUI.swift](../Sources/SignalUI.swift) | Verified desktop approval buttons, navigation to Codex questions, and floating alert overlays |
| [Sources/Tokens.swift](../Sources/Tokens.swift) · [Archive.cjs](../Sources/Archive.cjs) · [ClaudeTokens.swift](../Sources/ClaudeTokens.swift) | Codex session indexing, archive decoding, preserved deleted-session history, and Claude token attribution |
| [Sources/Chart.swift](../Sources/Chart.swift) · [UsageStyle.swift](../Sources/UsageStyle.swift) · [OutputRate.swift](../Sources/OutputRate.swift) | Trend/Bar charts, annual hover-focus HeatMap, 3D optical glass Skyline, and real-time `tok/s` / `tok/min` engine |
| [Sources/LocalUsage.swift](../Sources/LocalUsage.swift) · [LocalUsageRecords.swift](../Sources/LocalUsageRecords.swift) | Multi-client local JSONL / SQLite session parsers for OpenCode, Hermes, OpenClaw, WorkBuddy, Cursor, Kimi, Copilot, etc. |
| [Sources/ProviderHub.swift](../Sources/ProviderHub.swift) · [ProviderView.swift](../Sources/ProviderView.swift) · [ProviderActions.swift](../Sources/ProviderActions.swift) | Service setup, actions, and provider state across all 19 tracked clients |
| [Sources/ServiceInventory.swift](../Sources/ServiceInventory.swift) · [ServiceList.swift](../Sources/ServiceList.swift) · [ServiceStrip.swift](../Sources/ServiceStrip.swift) | App discovery, active-first ordering, and card scrolling |
| [Sources/ProviderCompletion.swift](../Sources/ProviderCompletion.swift) · [CodeTurns.swift](../Sources/CodeTurns.swift) · [CodeActivity.swift](../Sources/CodeActivity.swift) · [DatabaseTurns.swift](../Sources/DatabaseTurns.swift) · [ProviderTurn.swift](../Sources/ProviderTurn.swift) | Completion events, Claude Code process/hook telemetry, CLI turns, and database records |
| [Sources/ProviderJournal.swift](../Sources/ProviderJournal.swift) · [ProviderWindows.swift](../Sources/ProviderWindows.swift) | Recent task history and desktop control matching |
| [Sources/TaskPort.swift](../Sources/TaskPort.swift) · [Tools/orbit-task.swift](../Tools/orbit-task.swift) · [DeepTasks.swift](../Sources/DeepTasks.swift) | Local event port, CLI hook reporter & in-place approval bridge, and DeepSeek request groups |
| [Sources/ZstdReader.c](../Sources/ZstdReader.c) · [Vendor/zstd/](../Vendor/zstd/) | Bounded decoding of compressed Harness sessions |
| [Sources/PlanFetch.swift](../Sources/PlanFetch.swift) · [PlanTransport.swift](../Sources/PlanTransport.swift) · [PlanAccount.swift](../Sources/PlanAccount.swift) · [PlanModels.swift](../Sources/PlanModels.swift) · [PlanControl.swift](../Sources/PlanControl.swift) | Plan endpoints, transport, OAuth/CLI account bindings, and quota parsers |
| [Sources/DeepSeek.swift](../Sources/DeepSeek.swift) · [DeepSeekMeter.swift](../Sources/DeepSeekMeter.swift) · [DeepStatement.swift](../Sources/DeepStatement.swift) · [DeepStorage.swift](../Sources/DeepStorage.swift) | DeepSeek responses, relay metering, statements, and SQLite persistence |
| [Sources/WindowVisibility.swift](../Sources/WindowVisibility.swift) | Multi-display screen visibility, minimized detection, and window occlusion |
| [Sources/Model.swift](../Sources/Model.swift) · [Codex.swift](../Sources/Codex.swift) · [Clients.swift](../Sources/Clients.swift) · [KimiWork.swift](../Sources/KimiWork.swift) | Clients, quotas, tasks, context window occupancy, memory readings, and Codex/desktop observers |
| [Sources/VisibleStatus.swift](../Sources/VisibleStatus.swift) · [GeminiUsage.swift](../Sources/GeminiUsage.swift) · [Antigravity.swift](../Sources/Antigravity.swift) | Visible usage controls, Gemini limits, and standalone Antigravity client/CLI telemetry |
| [Sources/ChromeUsage.swift](../Sources/ChromeUsage.swift) · [UsageSchedule.swift](../Sources/UsageSchedule.swift) | Chrome requests and refresh scheduling |
| [Sources/RankingStore.swift](../Sources/RankingStore.swift) · [RankingView.swift](../Sources/RankingView.swift) | Model leaderboard cache, validation, and segmented field rankings |
| [Browser/](../Browser/) | Manifest V3 extension, native messaging, and installer |
| [Sources/IdleNotch.swift](../Sources/IdleNotch.swift) · [OrbitGlyph.swift](../Sources/OrbitGlyph.swift) · [OrbitArt.swift](../OrbitArt.swift) | Idle notch animation, dynamic menu bar icons, theme-adaptive glyph ink, and build-time halo artwork |
| [Icon.swift](../Icon.swift) · [Assets/](../Assets/) | Application icon and official service brand marks |
| [Tests/](../Tests/) | Native, UI verification, performance, browser, and installer tests |
| [docs/images/v3.2/](images/v3.2/) | Bilingual sample captures of Pulse Galaxy, projects, parallel activity, subscriptions and Recap |
| [docs/images/v3.1/](images/v3.1/) | Version 3.1 previews rendered with synthetic records |

## Tests with synthetic data

| Command | Coverage |
| --- | --- |
| `bash test.sh` | Quota windows, date boundaries, cancellation, duplicate completion, visibility, token reconciliation, database fixtures, service detection, and incremental reads |
| `bash verify.sh` | Real AppKit views with fixture data in a macOS graphical session. Covers navigation, scrolling, localization, charts, and animation. Transparent PNGs in `build/verification/` contain app layers. WindowServer supplies background blur at runtime. |
| `bash test.sh --relay` | Also binds loopback port 48921 for HTTP, split SSE, deduplication, and port-conflict tests. The upstream uses a mock URL protocol. No provider key or paid request is needed. |
| `build/providers --turn-watch --relay` | After the basic tests, exercises macOS file notifications, stopping observers, a separate local message port, CLI events, and the mock relay. Requires a free port 48921. Run the flags separately to isolate failures. |
| `bash test.sh --ax` | Uses offscreen permission fixtures for three clients. Checks window matching, foreground changes, dismissal, and duplicates. Requires Accessibility for the terminal. |

### Desktop regression checklist

- Open the dashboard from the notch, edge dock, and menu bar. Both the red close button and **⌘W** should restore the previous mode. A temporary visit must leave preferences untouched. Select the standalone window in Settings and confirm the explicit preference persists.
- Check that active tasks survive a GUI client closing, while idle closed clients move behind open ones. Verify manual card scrolling stays stable.
- Test local dates, incomplete first and last weeks, leap day, and daylight saving time on the annual heatmap. A missing sample and a recorded zero are distinct. Keep the pointer still during a redraw and check the tooltip.
- Hold a Codex file open, append 120 output tokens, and trigger repeated write notifications. Expect 12 tok/s before the file closes, without counting old or duplicate events. The task detail view must reconcile parent and child totals before showing a split.

## Profiling

Use a fresh process for each run. Keep the same Mac, display scale, and accessibility settings. Compare matching phases across several runs.

| Command | Workload |
| --- | --- |
| `bash verify.sh --profile` | One active task, 32 recent tasks, and 180 days of usage. Opens memory details ten times and cycles through the dashboard, tasks, chart, and collapse three times. |
| `bash verify.sh --profile --orbit` | Five seconds of hover, five seconds hidden, and twelve quick pointer transitions, compared with idle. |
| `bash verify.sh --profile --edge` | Twelve services, compact idle, expanded detail, 24 switches, and collapse. Each static phase lasts five seconds. |
| `bash verify.sh --profile --edge --rates` | Change the output rate 120 times with a service selected. The fixture flushes each update. Compare process CPU time after setup and peak physical memory. |
| `bash verify.sh --profile --workspace` | Thirty transitions between Tasks, Token, and Overview in the main window. |

`footprint` measures current physical memory in MiB. `high-water` is the process peak since launch. `CPU +` is elapsed user and kernel CPU time in milliseconds since the previous sample. Compare the current footprint after collapse with the same phase of another run. A peak does not describe idle use.

These tests isolate UI costs. They exclude client processes, WindowServer, real log ingestion, and the initial archive helper. Measure the installed app separately and record which panels were open. No individual reading establishes a memory ceiling.

## Runtime behavior

### Rendering and observation

The idle notch uses system pointer tracking over the camera area. The idle orbit and dock share a deduplicated list of running clients and active tasks. The pre-rendered texture loads on hover. Core Animation moves the icons around it every 9.6 seconds. Expanded dock rate updates redraw just the affected layer. Hiding or minimizing the window pauses chart and ranking updates while task observation continues. See [rankings](Rankings.md) for network and cache behavior.

Each running client has an Accessibility observer. Orbit coalesces events and scans on a low-priority serial queue. A follow-up check runs at startup. Three-second checks run only for background work or pending requests. Each scan is limited to five windows and 210 nodes per window. Approval controls must appear together. A generic confirmation button alone is insufficient.

In the Window inbox, check that changing requests before a redraw invalidates stale clicks and keyboard actions. Test opt-in CLI replies separately from Codex question navigation and the dedicated answer form. Run `bash test.sh --ax` in a graphical session with isolated windows. Verify that changing the document, thread, question, target controls or existing draft prevents an in-place action. Use the isolated `Tests/WorkspaceTests.swift` fixture to verify mixed requests, all four themes in both languages and PNG export to a private pasteboard. Check `build/verification/v38/` for the four rolling windows, 13 bilingual character posters, chart covers and the profile editor. Git tests use temporary repositories with synthetic authors. Confirm one local scan per Recap period and up to five usage-ranked logos. Check the four calendar periods independently of Recap and the shared Google fee.

[Pulse tests](../Tests/PulseTests.swift) cover five synthetic clients and test branch placement for 1–19 nodes. Check that the embedded view uses the notch banner, full screen takes over pending requests, and Esc restores one banner per outstanding request. Verify the draft survives, the red and yellow branches follow the same quadrant as their agent, faults affect only the corresponding link, and clicking a green light opens review without touching another request. Test captures use a texture from the same Metal pass. A live window is required to exercise drawable presentation, visibility throttling and the system menu. Do not approve a real request for a test. Run `bash verify.sh --profile --workspace --review` to append three 5,000-row report cycles to the normal 30-switch profile.

Clicking an alert revalidates the target window and control. Supported [Codex](https://learn.chatgpt.com/docs/reference/commands?shortcut-platform=windows&surface=web) and [Claude](https://support.claude.com/en/articles/14729294-open-claude-desktop-with-a-link) links use validated session UUIDs. Only an explicit click or a focused Window shortcut can press a verified one-time Allow or Deny button. Ambiguous controls support navigation only. Codex question detection consumes up to 256 KiB from a task file’s tail, skips partial lines, and recognizes `request_user_input` and `request_user_input_async`. An async acknowledgment leaves the question pending until an answer, failure, or turn end arrives.

### Usage indexing and output speed

The local index at `~/Library/Caches/local.clearlove.AgentIsland/tokens-v3.plist` stores file metadata, cursors, counts, and task IDs. Append-only reads resume after the last complete line. Active tasks check recent uncompressed files every three seconds. Opening a panel, changing tasks, or a periodic refresh can rediscover sessions. Completion triggers a local refresh independently of quota throttling. Collapsed quota checks follow the foreground or pinned service, with at least 55 seconds between automatic checks.

[OutputRate](../Sources/OutputRate.swift) holds separate ten-second output and sixty-second consumption windows. The next expiration schedules one update. Empty windows stop waking the app. File and directory notifications share a serialized cursor so long-lived open files still update. Old callbacks are ignored after watch changes. Rate calculations never mutate historical usage.

### Codex account and local totals

Longer ranges call `account/usage/read` through the bundled `codex app-server --stdio`. Quota and history requests share a serial queue. Successful reads are reused for 15 minutes. A failure delays the next attempt by at least 90 seconds. Manually refreshing ChatGPT invalidates history. Collapsed views don’t poll the account.

All-time usage prefers `summary.lifetimeTokens`. Charts use `dailyUsageBuckets` and leave missing trailing dates blank. If the buckets disagree with the lifetime figure, Orbit preserves the lifetime figure and flags the incomplete chart. Today and individual tasks use local data. When account history is unavailable, the selected period falls back to local history.

Task details stream the indexed files for a turn, maintain cumulative baselines, and compare each file’s breakdown with the index before reconciling the task total. Closing the detail view releases session data. Compressed Codex archives may require the Node runtime shipped with ChatGPT.

### Claude and Google clients

Claude reads the current organization’s `seven_day.utilization` from `plan-usage-history.json` to four decimal places. The organization is stored as a local digest. Changes establish a new baseline. A missing reading clears the limit. The ledger ignores replays, preserves historical plan factors, and can correct current-week attribution when Code logs arrive late. Chat usage is the positive remainder after subtracting measured Code usage.

Antigravity looks under `~/.gemini/antigravity/brain/<UUID>/.system_generated/logs/` for `transcript.jsonl`, then `transcript_full.jsonl` if needed. It skips project files and chunk directories. Each step uses the last valid Gemini counts, including failed steps with measurable usage. Grouping follows the preceding user input. While the card is visible, `agy usage --json` supplies Gemini windows at most once every three minutes automatically. Manual refresh can run sooner.

Gemini reads the current log and up to six earlier diagnostic tails of 4 MiB each for task times. `GeminiLedger` rejects old, overlapping, and duplicate weekly windows. It divides increases across distinct start times, allocating integer remainders in order. New completions can redistribute the last increment. The saved plan factor applies only to its original sample. `TIER2` and `TIER_NEON` identify Ultra. A multiplier requires explicit evidence and can be reused only across an identical weekly reset. See [local accounting](LocalUsage.md) and [Gemini setup](Gemini.md).

### Legacy DeepSeek data

[DeepStorage](../Sources/DeepStorage.swift) checks for both `cloudSync` and `cloudDays` in existing `usage-v3.sqlite` databases. It validates timestamps, dates, and counts before daily reconciliation. New databases don’t require the legacy tables. Statement replacement affects the previous manual statement only. Confirming a full API history clear removes legacy tables, relay records, and imports. [Regression tests](../Tests/ProviderTests.swift) cover loading, reopening, merging, and clearing.

Build 25 retired platform login and background billing sync. Companion 1.4.4 drops `offscreen` and DeepSeek Platform permissions. Upgrading from 1.4.0–1.4.3 retires obsolete scripts and background pages. Reload the extension after updating. Opt-in DeepSeek chat alerts remain separate.

## Chrome companion

```sh
bash Browser/build.sh
bash Browser/test.sh
```

The build produces `build/GeminiLink` and `build/Agent-Orbit-Gemini-macOS-arm64.zip`. Offline tests need Python 3 and a recent Node.js release (tested with Node 24). They use isolated directories for installation, updates, rollback, and downgrade protection. Fixtures exercise parsing, resets, reconnects, throttling, concurrent tasks, and native messaging.

The manifest’s `key` is public and fixes the extension ID. The installer checks [extension-id.txt](../Browser/Native/extension-id.txt) and the host accepts only the matching origin. Keep the manifest, registration, host, and tests in sync.

<details>
<summary>Optional checks that read local data or contact a signed-in service</summary>

These commands can expose personal task titles, usage, and reset times. Keep output and screenshots out of public commits.

```sh
# Inspect local task state and visible windows.
bash test.sh --local
# Read local archives and render usage views.
bash verify.sh --local
# Also compare account history through the signed-in client.
bash verify.sh --local --live
# After the Chrome tests, replay existing Gemini logs or check the bridge.
build/usage-timing --replay
build/link-check
```

With the extension installed, `build/link-check --read` makes one real Gemini usage query. `build/live-task --read` simulates a task and makes three real usage queries. Neither sends a chat message.

</details>
