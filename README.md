<p align="center"><strong>English</strong> &nbsp;·&nbsp; <a href="README.zh-CN.md">简体中文</a></p>

<h1 align="center">Agent Orbit</h1>
<p align="center">
  Native macOS companion for multi-agent developers.<br>
  Track live AI quotas, real-time <code>tok/s</code>, context capacity, token history, and in-place task approvals across 19 AI clients — without leaving your flow.<br>
  <sub>macOS 14+ &nbsp;·&nbsp; Apple silicon &nbsp;·&nbsp; Pure Swift &amp; AppKit &nbsp;·&nbsp; ~3.9 MB app &nbsp;·&nbsp; MIT</sub>
</p>

<p align="center">
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.1.0/Agent-Orbit-macOS-arm64.dmg"><strong>Download for Mac · v3.1.0</strong></a> &nbsp;·&nbsp;
  <a href="#install--upgrade">Install</a> &nbsp;·&nbsp;
  <a href="#supported-tools--boundaries">Supported Tools</a> &nbsp;·&nbsp;
  <a href="#repository--file-guide">File Guide</a> &nbsp;·&nbsp;
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/tag/v3.1.0">Release Notes</a>
</p>

![Agent Orbit 3.1 standalone Bento dashboard in native macOS 26 Liquid Glass showing daily tokens, quota rings, tinted active tasks, proportional activity distribution, and Mac memory. Sample data.](docs/images/v3.1/window-glass.jpg)

<p align="center"><sub>All screenshots use simulated sample data and fictional ranking placeholders. The app supports both English and Simplified Chinese.</sub></p>

---

## Highlights

- **5 Native Display Modes** — MacBook **Notch** (default), **Edge Dock**, **Menu Bar** (120 Hz two-stage Dot-style glide), **Standalone Window**, and the new freely draggable **Floating Orb**.
- **4 Global Appearance Themes** — Switch globally across every surface between **Liquid Glass** (default), **Light**, **Dark**, and **Warm** (organic ambient canvas), with automatic dark-ink monochrome logos on light surfaces.
- **19 AI Services & Local-First Tracking** — Independent **Antigravity** (standalone app, embedded `Gemini.app` CodeMode, and local `language_server` Connect-RPC without requiring standalone `agy`), **ChatGPT / Codex**, **Gemini & Gemini CLI**, **Claude & Claude Code** (with PID session liveness), **DeepSeek**, **Grok**, **Kimi**, **MiniMax**, **Qwen**, **Zhipu GLM / ZCode**, **Doubao / Ark**, **Tencent TokenHub / CodeBuddy**, standalone **WorkBuddy**, **Baidu Qianfan**, plus local-first adapters for **Hermes**, **OpenClaw**, **OpenCode**, **Cursor**, and **GitHub Copilot**.
- **Real-Time Telemetry & Context Left** — Per-request timed output speed (`tok/s`), 60-second burn rate (`tok/min`), and remaining context window (`Context left XX%`) across 16 single-call-capable services, plus local **deleted-session archives** so 30-day log cleanup never erases historical charts.
- **In-Place Approvals & Replies** — Handle verified desktop permission prompts (`Allow` / `Deny`) or opt-in CLI hooks (`orbit-task --wait`) directly from the Notch, Edge Dock, Menu Bar, or a non-activating floating alert when the Window is minimized. Never auto-approves without an explicit user click.
- **Optical Crystal 3D Skyline & Column-Focus HeatMap** — Explore usage across editorial **Line**, ghost-track **Bars**, desaturated **HeatMap** (hover any week column to focus it while dimming others), and faceted translucent **3D Optical Glass Skyline** prisms.
- **Lightweight & Private** — Native Swift/AppKit binary (~3.9 MB), zero Electron overhead, read-only local log inspection, zero credential copying, and no screen recording required.

---

## Five ways to keep an eye on your agents

### 1. MacBook Notch (Default)
Click the notch to inspect up to three active services at a glance with 5-hour and weekly quotas, reset countdowns, Mac memory, and a 7-day trend. Live `tok/s` / `tok/min` appears in a dedicated footer pill so top-right memory never hides. Hover the idle notch to see active clients orbiting the black hole.

![Notch overview showing ChatGPT, Gemini, and independent Antigravity quotas, reset countdowns, Mac memory, and daily total. Sample data.](docs/images/v3.1/notch.jpg)

### 2. Floating Orb (New in 3.1)
A freely draggable `.floating`-level cosmic HUD that stays above regular apps without obstructing full-screen video or Spotlight. When idle and all agents are minimized, it retracts to a 58 pt twinkling Black Hole sphere. Opening any desktop agent (such as standalone Antigravity) or starting a task automatically reveals the dynamic open **C-arc** (scaling smoothly from 1 to 7 items with a refined ambient node halo) and the right vertical **telemetry capsule** (`tok/s` / quota + Mac memory). Clicking the core opens the unified dashboard right beside the anchored Orb.

| Active Floating Orb (Liquid Glass) | Floating Orb (Warm Theme) |
| :---: | :---: |
| ![Floating Orb active with Antigravity highlighted in the open C-arc, perimeter quota arc, and vertical telemetry capsule. Sample data.](docs/images/v3.1/orb-active.jpg) | ![Floating Orb in Warm theme with dark-ink monochrome icons and botanical green energy ring. Sample data.](docs/images/v3.1/orb-warm.jpg) |

### 3. Menu Bar (Two-Stage Dot-Style Glide)
The status icon dynamically mirrors your active service and morphs to an upward chevron when open. Clicking glides down a Stage-1 compact summary card with live rate, active quota, and Mac memory at 120 Hz. Scrolling downward smoothly stretches and expands into the full bottom-newest Stage-2 dashboard; upward swipes cleanly fold back to Stage 1 and into the menu bar.

| Stage 1 · Compact Summary | Stage 2 · Bottom-Newest Dashboard |
| :---: | :---: |
| ![Menu bar stage-1 compact glass card with live tok/s, active quota ring, today total, and Mac memory. Sample data.](docs/images/v3.1/menu-compact.jpg) | ![Menu bar stage-2 dashboard showing newest service at the bottom, Mac memory, and 7-day sparkline. Sample data.](docs/images/v3.1/menu-full.jpg) |

### 4. Edge Dock
Docks to either screen edge with seamless sweeping S-curves. Stays active whenever a desktop agent is open; when completely idle it retracts into a slim edge handle with a transparent Black Hole hover peek. Clicking expands the vertical service rail with Mac memory and Settings built in, and keeps the rail pinned beside both the inspector and Settings.

| Edge Dock Inspector | Idle Black Hole Peek |
| :---: | :---: |
| ![Edge dock inspector showing ChatGPT quotas, today/month tokens, and tinted active task card. Sample data.](docs/images/v3.1/edge-dock.jpg) | ![Idle edge dock hover peek revealing orbiting active clients around a miniature black hole. Sample data.](docs/images/v3.1/edge-peek.jpg) |

### 5. Standalone Window
A full Bento workspace with unified 14 pt grid alignment, sidebar presence indicators, top-right Mac memory / live rate pill, tinted running-task cards, and a proportional multi-segment activity bar. Clicking the black hole from any compact mode opens the window temporarily (**⌘W** returns you to your prior mode); choose **Settings → Display mode → Window** to make it permanent. Background updates never steal focus or pull you out of full-screen Spaces.

---

## Four global themes

Switch in **Settings → Appearance** to theme all five display modes simultaneously. Solid themes disable behind-window blur to save GPU budget, and both Light and Warm themes automatically tint monochrome white logos (OpenAI, Orbit, Grok, Kimi, Cursor, Copilot, OpenCode, Hermes) to dark ink.

| Warm (Organic Ambient) | Light (Architectural) | Dark (Matte Graphite) |
| :---: | :---: | :---: |
| ![Warm theme window with peach-to-sage ambient canvas, white elevated cards, and botanical green accents. Sample data.](docs/images/v3.1/window-warm.jpg) | ![Light theme window with crisp cool-neutral canvas, pure white cards, and cobalt blue accents. Sample data.](docs/images/v3.1/window-light.jpg) | ![Dark theme window with matte charcoal graphite surfaces and warm coral-terracotta accents. Sample data.](docs/images/v3.1/window-dark.jpg) |

---

## Interactive charts & model rankings

Open **Token** in any mode to filter by service or time span (`Today`, `7 days`, `1 month`, `1 year`, `All`) and switch across four glow-free, precision charts:

- **3D Optical Glass Skyline** — Translucent chamfered crystal prisms rendered back-to-front over an etched isometric glass grid with floor caustics, internal optical core spines, angled specular reflections, and theme-matched glass materials (*Glacial Sapphire* in Glass, *Clear Cobalt* in Light, *Smoked Amber Quartz* in Dark, *Celadon Jade* in Warm). Hover any spire for exact date and token totals.
- **Column-Focus Annual HeatMap** — Desaturated tonal calendar where each column is a week. Hovering any week focuses that column at 100% clarity while dimming all other columns to 24% so patterns stand out immediately.
- **Editorial Line & Ghost-Track Bars** — Crisp vector curves and rounded bars over dashed reference grids with zero neon blur.

| 3D Optical Crystal Skyline (Glass) | Celadon Jade Skyline (Warm) |
| :---: | :---: |
| ![3D isometric optical glass skyline over a full year in Liquid Glass theme. Sample data.](docs/images/v3.1/skyline-glass.jpg) | ![3D isometric celadon jade crystal skyline in Warm theme. Sample data.](docs/images/v3.1/skyline-warm.jpg) |

| Annual HeatMap · Week-Column Focus | Model Rankings (Epoch ECI & Arena) |
| :---: | :---: |
| ![Annual heatmap with hovered December week column focused at full clarity and surrounding columns dimmed. Sample data.](docs/images/v3.1/heatmap-focus.jpg) | ![Model rankings view with unified segmented scope, category, and methodology tabs. Fictional sample data.](docs/images/v3.1/rankings.jpg) |

---

## In-place approvals, CLI hooks & minimized alerts

When a supported agent asks for permission or needs an answer, Orbit surfaces an alert banner directly from the Notch, Edge Dock, Menu Bar, or — when Standalone Window is minimized or hidden — a **non-activating top-right floating alert capsule** plus a Dock badge:

![In-place permission banner allowing direct Allow or Deny action from the notch without switching windows. Sample data.](docs/images/v3.1/inline-action.jpg)

- **Verified Desktop Controls**: Uses macOS Accessibility (never screen recording) to verify paired approve/deny buttons before enabling one-click in-place `Allow` / `Deny`. Unsupported dialogs jump straight to the originating app.
- **Opt-In CLI Hook (`orbit-task --wait`)**: CLI agents can request interactive approval or quick-reply answers over Orbit's local Mach/socket port:
  ```sh
  # Request interactive permission approval (returns allow/deny JSON on stdout)
  "/Applications/Agent Orbit.app/Contents/MacOS/orbit-task" \
    --wait --kind permission --service claude --title "Run migration script"

  # Request a quick-choice or free-text answer
  "/Applications/Agent Orbit.app/Contents/MacOS/orbit-task" \
    --wait --kind question --service codex --title "Deploy target?" --options "Staging,Production"
  ```
- **Strict Safety Boundary**: Orbit **never** auto-approves a request or submits a reply without an explicit user click.

---

## Supported tools & boundaries

Orbit only displays services it detects on your Mac, services you explicitly connect, or services with recorded usage. Newly installed desktop or Electron apps register automatically on launch or activation without restarting Orbit.

> **Legend:** **Verified** = confirmed on a Mac with live traffic · **✓** = implemented and verified with automated fixtures · **Est.** = apportioned from official weekly quota delta · **Cond.** = requires an explicit event, UI control, or permission · **—** = not available from this source (never fabricated).

<details open>
<summary><strong>Supported Tools in Detail (19 services · data paths, limits, tokens, live rates &amp; actions)</strong></summary>

| Service / Client | Local Data Path / Source | Quotas &amp; Reset | Token History &amp; Archive | Live `tok/s` &amp; Context Left | Task Alerts &amp; In-Place Action |
| --- | --- | :---: | :---: | :---: | :---: |
| **ChatGPT / Codex** | `~/.codex/`, `codex app-server` (multi-path discovery + CLI rollout fallback) | **Verified** 5h &amp; Weekly (`resetsAt + 30s` refresh) | **Verified** local + archived + account days | **Verified** timed `tok/s` · Context ✓ | Turn state · Desktop AX **Allow/Deny** · Questions |
| **Antigravity** | `~/.gemini/antigravity/brain`, `~/.gemini/antigravity-ide/brain`, local `language_server` Connect-RPC or `agy` | ✓ Independent pools (RPC fallback, no `agy` required) | ✓ Gemini/Claude/GPT steps + archive | ✓ `created_at`→mtime `tok/s` · Context ✓ | State/step · Tool prompts · Embedded `Gemini.app` CodeMode detection |
| **Gemini &amp; Gemini CLI** | `Gemini.app` AX / optional Chrome bridge, `~/.gemini/tmp/` | **Verified** 5h &amp; Weekly (desktop / Chrome) | **Verified** CLI messages + Est. chat | ✓ CLI output · Context ✓ | Desktop log · CLI live turns · Desktop AX **Allow/Deny** |
| **Claude &amp; Claude Code** | `~/.claude/projects/`, `~/.claude/sessions/<pid>.json`, Claude desktop | ✓ Desktop windows &amp; tier detection | ✓ Saved replies + cache + archive | ✓ Reply split · Context ✓ | PID liveness &amp; ghost retirement · Desktop AX **Allow/Deny** · `AskUserQuestion` |
| **DeepSeek (Harness &amp; API)** | Harness Zstd/JSONL logs, API Key (balance only), CSV/ZIP statements, optional local relay | ✓ API prepaid balance (Key) / Cond. desktop | **Verified** local + legacy totals + statements | **Verified** Harness / relay `tok/s` · Context ✓ | Main log / relay · Interaction &amp; question events |
| **Kimi (Code &amp; Work)** | Kimi Code local wire logs, Kimi Work desktop, regional subscription Key / Moonshot API | ✓ 5h–30d windows + Moonshot wallet | **Verified** Kimi Work + local sessions | ✓ Wire events · Context ✓ | **Verified** completion · Approval &amp; question events |
| **Grok Build** | Local Grok CLI / inference logs, Grok Build CLI | ✓ CLI or billing period | ✓ Local turns &amp; sessions | ✓ Local turns · Context ✓ | Turn state · Cond. approval/question |
| **MiniMax (Code / M Plan)** | Local v2 SQLite databases &amp; logs, regional Key or `mmx` | ✓ Plan windows + wallet | ✓ Local DB &amp; snapshots | ✓ Timestamped v2 · Context ✓ | v2 DB turns · Synchronized questions |
| **Zhipu GLM / ZCode** | Local ZCode logs/DB, mainland BigModel / global Z.ai plan Key | ✓ Plan windows + balance + MCP pool | ✓ Local logs + 2-day model totals | ✓ Timed DB turns · Context ✓ | Turn state · Cond. approval/question |
| **Qwen Code / Model Studio** | `~/.qwen/` local logs, `bl` CLI | ✓ Personal Token Plan via `bl` | ✓ Deduplicated assistant replies | ✓ Assistant output · Context ✓ | Turn / checkpoint · Explicit wait state |
| **Doubao / Volcengine Ark** | `arkcli`, optional connected subscription page | ✓ Subscription page or `arkcli` | ✓ 7-day hourly Agent Plan only | — | Cond. via `orbit-task` or browser |
| **Tencent TokenHub / CodeBuddy** | Local CodeBuddy sessions, `tccli` | ✓ Personal TokenHub plan | ✓ Local sessions | ✓ Timestamped output · Context ✓ | Local turn · Desktop AX |
| **WorkBuddy (Standalone)** | `~/.workbuddy` local sessions, personal access token | ✓ WorkBuddy credits | ✓ Local sessions | ✓ Timestamped output · Context ✓ | Local turn · Desktop AX |
| **Baidu Qianfan** | Connected console page via optional Chrome extension | ✓ Visible page quota &amp; period | — | — | Cond. browser |
| **Hermes Agent** | `~/.hermes/state.db` (read-only SQLite) | — | ✓ Multi-model sessions + archive | ✓ Timed output · Explicit context | Local turn activity / `orbit-task` |
| **OpenClaw** | `~/.openclaw` session JSONL logs | — | ✓ Local sessions + archive | ✓ Live output · Context ✓ | Live task &amp; turn activity |
| **OpenCode** | OpenCode local SQLite DB &amp; legacy message logs | — | ✓ Local sessions + archive | ✓ Timed output · Context ✓ | Live turn activity |
| **Cursor** | Local Cursor Agent transcripts (read-only, zero auth access) | — | ✓ Local transcripts + archive | ✓ Output delta · Context ✓ | Live turn activity |
| **GitHub Copilot** | `~/.copilot/session-state` (read-only local logs) | — | ✓ Local usage &amp; cache + archive | ✓ Output delta · Context ✓ | Live turn activity |

</details>

### What is NOT supported (explicit boundaries)

| Area | Current Boundary / Reason |
| --- | --- |
| **Windows / Linux / Intel Mac** | Not supported. Native Swift/AppKit arm64 build targeting Apple silicon on macOS 14 or later. |
| **Multi-device cloud sync / remote SSH collectors** | Not included. Orbit is strictly single-Mac, local-first, with no background cloud hub. |
| **Browser credential copying or hidden background tabs** | Explicitly forbidden. Orbit never copies cookies/tokens from browsers or spawns hidden tabs to scrape billing pages. |
| **Silent or automatic permission approval** | Explicitly forbidden. Every `Allow`, `Deny`, or reply requires a direct user click. |
| **Fabricated quotas, zero-filling missing data, or balance-to-token reverse math** | Explicitly forbidden. Missing limits render as `—`; prepaid balances never fabricate historical token counts; unknown model context limits remain hidden rather than guessed. |
| **DeepSeek Platform web login / closed-page sync** | Retired in v3.0 (Build 25) due to unreliable closed-page auth. Legacy daily totals remain preserved read-only alongside local Harness, CSV/ZIP imports, and the opt-in relay. |
| **Apple Notarization** | Release binaries use ad hoc signing (`codesign --sign -`). Verify SHA-256 checksums before opening. |

For per-client verification logs and accounting rules, see [docs/AgentCapabilities.md](docs/AgentCapabilities.md) and [docs/LocalUsage.md](docs/LocalUsage.md).

---

## Install & upgrade

1. Quit any running version of Agent Island or Agent Orbit (**Settings → Quit**).
2. Download [**Agent-Orbit-macOS-arm64.dmg**](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.1.0/Agent-Orbit-macOS-arm64.dmg), open it, and drag **Agent Orbit** into **Applications** (replace the older copy to preserve all preferences, Keychain entries, and usage archives).
3. Eject the disk image and launch **Agent Orbit** from Applications.
4. Click **+** in the panel to manage services. To enable desktop window detection and verified in-place approval prompts, authorize **Agent Orbit** in **System Settings → Privacy & Security → Accessibility**.

> [!IMPORTANT]
> Release packages use ad hoc signatures without Apple notarization. Always verify the [SHA-256 checksums](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.1.0/SHA256SUMS.txt) before opening. If macOS cannot verify the developer, follow [Apple's Gatekeeper guide](https://support.apple.com/en-us/102445). If desktop alerts stop after upgrading an ad-hoc build, remove the stale entry in Accessibility (`−`) and re-add `/Applications/Agent Orbit.app` (`+`).

**Optional Chrome companion (1.4.4):** For Gemini background quota refresh and supported subscription pages, download [Agent-Orbit-Gemini-macOS-arm64.zip](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.1.0/Agent-Orbit-Gemini-macOS-arm64.zip) and see [docs/Gemini.md](docs/Gemini.md). All local session tracking works without Chrome.

<details>
<summary>Verify checksums, build from source, or uninstall</summary>

```sh
# Verify DMG checksum
grep '  Agent-Orbit-macOS-arm64.dmg$' SHA256SUMS.txt | shasum -a 256 -c -

# Build and test locally (requires Apple Command Line Tools on Apple silicon)
bash test.sh
bash verify.sh
bash build.sh
```

To uninstall, quit Agent Orbit in Settings, move `/Applications/Agent Orbit.app` to Trash, and remove its Accessibility entry. If you installed the Chrome companion, follow [docs/Gemini.md#uninstall](docs/Gemini.md#uninstall).

</details>

---

## Privacy & architecture

- **Local-first storage**: Usage indexes and deleted-session archives live under `~/Library/Caches/local.clearlove.AgentIsland/` (retaining the original Agent Island bundle ID for seamless upgrades). Manually entered API keys live in macOS Keychain.
- **Zero prompt exfiltration**: Prompts, source code, and model outputs never leave your Mac. Task logs store only source, state, timestamps, opaque ID hashes, and token counts.
- **Opt-in relay boundary**: The local DeepSeek HTTP relay is off by default and processes headers/bodies strictly in memory when enabled.
- **Resource discipline**: Compiled with `-Osize -whole-module-optimization -dead_strip`, shared icon caching, GPU-composited directional glass rims, and explicit backing-surface release on panel collapse.

---

## Repository & file guide

| Path | Description |
| --- | --- |
| [Sources/Controller.swift](Sources/Controller.swift) | Core application lifecycle, hot-installed client registration, Space-safe Window activation, timers, theme switching, alert queue, and in-place approval/reply routing |
| [Sources/Presentation.swift](Sources/Presentation.swift) | Five display modes (`notch`, `edge`, `menu`, `window`, `orb`), dynamic Menu Bar icon switching, Floating Orb desktop-visible vs minimized state machine, and standalone window delegate |
| [Sources/OrbitGlass.swift](Sources/OrbitGlass.swift) | Four-layer macOS 26 Liquid Glass host (`NSGlassEffectView` for rounded panes, exact-path `NSVisualEffectView` `maskImage` for curved Bézier shapes), G3 continuous curvature, and Light/Dark/Warm solid materials |
| [Sources/FloatingOrb.swift](Sources/FloatingOrb.swift) | Modular 3-layer Floating Orb HUD: GPU-twinkling 58 pt Black Hole core, dynamic 1–7 item open C-arc capsule with ambient node halos, right vertical telemetry pod, and hover mini detail card |
| [Sources/EdgeDock.swift](Sources/EdgeDock.swift) | Sweeping S-curve Edge Dock rail, idle slim edge handle, transparent Gargantua Black Hole hover peek, hover detail bridge, and theme-aware service accent palettes |
| [Sources/Panel.swift](Sources/Panel.swift) | Floating `TopPanel` host, 120 Hz real-window Dot-style Menu Bar slide animations, and Notch bezel outline paths |
| [Sources/IslandView.swift](Sources/IslandView.swift) | Main Retina canvas, semantic 4-theme color palette, Notch/Settings/Banner rendering, inline Allow/Deny/Reply controls, and partial layer patching |
| [Sources/Workspace.swift](Sources/Workspace.swift) · [WorkspaceHome.swift](Sources/WorkspaceHome.swift) · [WorkspaceDetail.swift](Sources/WorkspaceDetail.swift) | Dribbble-inspired 14 pt Bento Window layout, smooth grain-free acrylic cards, top-bar memory pill, tinted running task cards, proportional stacked activity bar, and Token view |
| [Sources/Chart.swift](Sources/Chart.swift) · [UsageStyle.swift](Sources/UsageStyle.swift) | Interactive `ChartProbe`, glow-free editorial Line & ghost-track Bars, desaturated column-focus annual HeatMap, and back-to-front 3D Optical Glass / Crystal Skyline (`SkylineGrid`) |
| [Sources/RankingView.swift](Sources/RankingView.swift) | Live Epoch AI ECI & Arena model leaderboards with unified segmented scope, category, and methodology tabs |
| [Sources/Model.swift](Sources/Model.swift) | Core domain types, `OrbitTheme`, `ModelContextWindow` table across 16 services, quota windows, and task models |
| [Sources/Tokens.swift](Sources/Tokens.swift) · [LocalUsage.swift](Sources/LocalUsage.swift) · [LocalUsageRecords.swift](Sources/LocalUsageRecords.swift) | Incremental session readers, deduplication, deleted-session local archive persistence, and local adapters for Hermes, OpenClaw, OpenCode, Cursor, Copilot, and WorkBuddy |
| [Sources/OutputRate.swift](Sources/OutputRate.swift) · [SignalUI.swift](Sources/SignalUI.swift) | Per-request timed `tok/s`, 60-second `tok/min`, `<30 min` live context seeding, and quota ring rendering |
| [Sources/Codex.swift](Sources/Codex.swift) · [Antigravity.swift](Sources/Antigravity.swift) · [VisibleStatus.swift](Sources/VisibleStatus.swift) | Multi-path Codex discovery & `resetsAt + 30s` adaptive refresh, Antigravity local `language_server` Connect-RPC fallback, and embedded `Gemini.app` CodeMode detection |
| [Sources/CodeActivity.swift](Sources/CodeActivity.swift) · [CodeTurns.swift](Sources/CodeTurns.swift) · [DatabaseTurns.swift](Sources/DatabaseTurns.swift) | Claude Code PID session tracking, Gemini CLI live turns, Antigravity `created_at`→mtime step timing, and SQLite/JSONL turn readers |
| [Sources/Permission.swift](Sources/Permission.swift) · [TaskPort.swift](Sources/TaskPort.swift) · [Tools/orbit-task.swift](Tools/orbit-task.swift) | Verified desktop AX in-place Allow/Deny, local Mach/socket event port, and `orbit-task --wait` interactive CLI hook binary |
| [Sources/OrbitGlyph.swift](Sources/OrbitGlyph.swift) · [Assets/](Assets/) | Cached official bundled PNG brand logos (with automatic dark-ink tinting on light/warm themes) and vector Black Hole glyph |
| [Browser/](Browser/) | Optional Chrome Manifest V3 extension (`1.4.4`), native messaging host, and installer |
| [Tests/](Tests/) · [test.sh](test.sh) · [verify.sh](verify.sh) · [build.sh](build.sh) | Automated unit fixtures (333 checks), offscreen AppKit UI & visual regression suite (312 checks), performance profiler, and release packager |
| [docs/](docs/) · [docs/images/v3.1/](docs/images/v3.1/) | Bilingual user guides, capability matrix, architecture docs, and synthetic v3.1 preview screenshots |

---

## Credits & license

- Licensed under the [MIT License](LICENSE).
- Service brand icons sourced from LobeHub under [Assets/Lobe-LICENSE.txt](Assets/Lobe-LICENSE.txt).
- Compressed session logs decoded via bundled Zstandard ([Vendor/zstd/LICENSE](Vendor/zstd/LICENSE)).
- Inspired in part by local-first telemetry architecture in [Javis603/token-monitor](https://github.com/Javis603/token-monitor).
- Agent Orbit is an independent project with no affiliation with OpenAI, Google, Anthropic, or any listed provider.
