# Agent Orbit · Product brief

**English** · [简体中文](#简体中文) · [Start here](handoff.md) · [Feature matrix](docs/AgentCapabilities.md)

Reviewed 2027-01-02 · v3.1.0 (Build 33) shipped to `/Applications/Agent Orbit.app`, packaged under `build/releases/v3.1.0/`, pushed to GitHub `main`, and published as GitHub Release `v3.1.0`; acceptance checks and upgrade-protection boundaries remain unchanged from Phase 3h.

## Purpose

People who work with several AI clients on a Mac should be able to answer three questions without interrupting their work. How much quota or credit remains? Which task needs attention? Where did the tokens go? Keep the app light enough to leave running. Start with the evidence each client exposes.

The current target is Apple silicon, macOS 14 or later. The Swift/AppKit app runs independently of the optional Chrome companion. Native services cover ChatGPT/Codex, Gemini, independent Antigravity (including embedded Gemini.app CodeMode), and Claude. Extended providers cover Grok, DeepSeek, Kimi, MiniMax, Qwen, Doubao, Zhipu, Tencent AI (TokenHub/CodeBuddy), Baidu, standalone WorkBuddy, plus local-first CLI/IDE tools Hermes Agent, OpenClaw, OpenCode, Cursor, and GitHub Copilot — all using official bundled logos. Coverage varies by product and source.

## Acceptance checks

| Area | Observable result | Where to verify |
| --- | --- | --- |
| Discovery and order | A clean profile never shows the whole catalog as connected. Detected, configured, or previously used services appear. Newly installed/launched desktop clients (including Electron apps such as standalone `Antigravity.app`, `Antigravity IDE.app`, `Cursor`, `OpenCode`, `WorkBuddy`, `Claude`, `ChatGPT`) auto-register into inventory and start live watchers on launch or activation without restarting Agent Orbit; background `Gemini.app` never hijacks standalone `Antigravity.app` foreground identity. Active tasks precede running clients, then history, with recent activity first within each group. Closing a GUI leaves an independent running task intact. | [Service order](Sources/ServiceList.swift), [inventory fixtures](Tests/ServiceInventoryTests.swift), [Presentation](Sources/Presentation.swift) |
| Overview | Up to three cards at once in the notch. Drag, wheel, or swipe to see more. Keep the token trend and the top **+** with its service-management tooltip. Show plan limits and/or balance where known. Unknown quota stays unavailable. | [Panel tests](Tests/PanelTests.swift), [design](design.md) |
| Display modes | Five modes — Notch (fresh-install default), Edge Dock, Menu Bar, Window, and Floating Orb — plus four global appearance themes (`Liquid Glass` default, `Light`, `Dark`, and Agri-Farm-inspired `Warm`) work across all surfaces in both languages, with monochrome white icons automatically tinted to dark ink on light/warm surfaces. Rounded-rect/circular surfaces in `Liquid Glass` use native macOS 26 4-layer Liquid Glass with smooth grain-free `0.14` frosted secondary cards (`pane`), while arbitrary curved Bézier silhouettes (Edge Dock concave S-curves and Floating Orb open C-arc) use exact-path `NSVisualEffectView` `maskImage` backdrops; solid themes disable behind-window blur cleanly. Floating Orb activates and illuminates the active desktop agent whenever any non-minimized agent window is visible on screen (even between turns) or a job streams, retracts cleanly to its 58 pt Black Hole sphere when all agents are minimized and idle, and highlights selected/active nodes via a refined tailless ambient halo. Window mode shares a Dribbble-inspired Bento 14 pt grid across all 4 themes (exact sidebar/card top & bottom alignment, top-right status/memory pill, tinted running task cards, proportional stacked activity bar, frosted Rankings row-2 segmented bar, unified Settings, non-focus-stealing fullscreen behavior, and theme-matched minimize backing). | [Presentation](Sources/Presentation.swift), [EdgeDock](Sources/EdgeDock.swift), [FloatingOrb](Sources/FloatingOrb.swift), [OrbitGlass](Sources/OrbitGlass.swift), [Panel](Sources/Panel.swift), `bash verify.sh` |
| Task lifecycle | Test completion, failure, permission, and question signals the source supports, plus Claude Code PID session liveness and Gemini CLI live turns. Cancellations and historical imports stay silent. A late count fills the original task once. Explicit user-clicked in-place Allow/Deny works for verified desktop AX prompts and opt-in `orbit-task --wait` CLI hooks (including quick-reply/text answers); unsupported tools jump directly to the originating app. | [Permission](Sources/Permission.swift), [TaskPort](Sources/TaskPort.swift), [CodeActivity](Sources/CodeActivity.swift) |
| Usage | One total per service across known sources. Replaying, relocating, compressing, or restoring a session must not increase the total. Deleted or pruned sessions retain historical hourly buckets via local archive (`token-archive-v1.plist` / `provider-archive-v1.plist`). Count cached input once. Keep current usage, account history, task totals, and context limits distinct. A missing count is a dash. | [Tokens](Sources/Tokens.swift), [LocalUsage](Sources/LocalUsage.swift), `bash test.sh` |
| Live activity | While working, prefer per-request timed output speed (`tok/s`, including Antigravity `created_at`→flush-mtime step completion timing, falling back to trailing 10s when unanchored), then trailing 60s total consumption (`tok/min`), then a known reset countdown, then the animated black hole in the notch. Pending interactions take precedence. Display remaining context capacity (`上下文剩余 XX%` / `Context left XX%`) across all 16 single-call-capable services (seeded immediately on launch/mode switch from recent <30 min sessions, never fabricating unknown model limits or cumulative sums). Clear stale readings. | [Rate logic](Sources/OutputRate.swift), [ModelContextWindow](Sources/Model.swift), [panel tests](Tests/PanelTests.swift) |
| History and rankings | Hover the first and last valid days, leap day when present, and dates around a clock change across glow-free editorial Line (dashed gridlines), architectural ghost-track Bars, desaturated tonal HeatMap (interactive annual week-column hover focus dimming other columns to 24%), and 3D Isometric Optical Glass / Crystal Prism Skyline (translucent faceted prisms with internal optical core, angled specular reflections, chamfered crystal crowns, and diamond-cap hover readout). Verify tooltip and selected service across all 4 themes. Rankings row-2 category tabs sit inside a clear segmented pill bar matching row 1. Show board source, date, and score interval when available. Preserve a valid cached result after network failure. | [Charts](Sources/Chart.swift), [UsageStyle](Sources/UsageStyle.swift), [RankingView](Sources/RankingView.swift), [ranking tests](Tests/RankingTests.swift) |
| Resource use | For rendering or monitoring changes, compare matched idle, active, repeated-switch, and post-collapse samples. Report footprint, peak, RSS, CPU, duration, and responsiveness separately. Investigate regressions before calling an optimization successful. | [Profiling](docs/Development.md#profiling), [baseline](status.md) |

## Protect across upgrades

- Preserve the bundle ID `local.clearlove.AgentIsland`, preferences, Keychain entries, usage history, task identifiers, historical DeepSeek daily totals, and the original Agent Island data paths. Keep the Chrome extension identity, native host registration, and bridge compatible. Changing any of these requires an explicit migration plan and verification.
- Keep local history available without a new prompt, paid request, or browser extension when the source provides it. A DeepSeek key reads the balance only. Do not restore the retired platform sign-in or closed-page billing path. Retain the opt-in relay boundary and never count browser status as a billing feed.
- Preserve the black-hole identity, accessibility fallbacks, source attribution and licenses. No release promises for unconfirmed providers, memory ceilings, next version, timeline, Intel support, or notarization. These remain **待确认** until supported by evidence or an explicit decision.

## 简体中文

2027-01-02 复核 · v3.1.0（Build 33）已覆盖安装至 `/Applications/Agent Orbit.app`、打包至 `build/releases/v3.1.0/`、推送至 GitHub `main` 并发布 `v3.1.0` Release；产品范围、验收标准与升级保护项沿用 Phase 3h 无变更。

**目标**　让同时使用多个 AI 客户端的 Mac 用户快速知道剩余额度、哪些任务需要处理、Token 花在了哪里。程序要适合长期常驻。当前为 Apple 芯片、macOS 14 及以上，原生 Swift/AppKit，Chrome 组件可选。[十二家服务的支持边界](docs/zh-CN/AgentCapabilities.md)按具体产品和数据源判断。

**验收**

1. 新用户只看到本机识别、已连接或有记录的服务。排序优先进行中的任务，其次运行中的客户端，再到历史服务，组内按最近活动排列。关闭窗口不应误停独立任务。
2. 刘海首屏最多三张卡，拖拽、滚轮和触控板均可切换。保留右下趋势预览与顶部加号提示。概览只展示可确认的套餐额度、余额或暂无数据。
3. 四种形态各有布局。边栏闲置缩为可见凸边并带黑洞悬停彩蛋，移出自动收起，长速率自动分行；菜单栏随活跃服务动态切换图标；独立窗口最小化或隐藏时用非激活浮窗与 Dock 角标提醒。中英文分别验证。
4. 按来源逐项核对完成、异常、权限、问答，以及 Claude Code 进程级状态与 Gemini CLI 实时任务。取消和补录不发完成通知。用户主动点击支持桌面端原地允许/拒绝与自愿接入的 `orbit-task --wait` CLI 钩子审批/回复；无反写接口的工具一键直达原应用。
5. 同一服务合并多来源，重复回放、压缩归档或恢复不增加总数，已删旧会话通过本机归档保留历史小时汇总，缓存命中只计一次。运行中优先单次真实计时 `tok/s`，其次近 60 秒总消耗 `tok/min`、重置倒计时与动态黑洞。待处理请求优先。
6. 热力图核查首末日、闰日、时区和悬停日期。榜单保留来源、日期、可用的评分区间和失败时的有效缓存。性能改动需同场景比较收起、活跃、反复切页和回收后的读数。具体入口见上表和[开发指南](docs/zh-CN/Development.md)。

**保护项**　保留应用标识、偏好、钥匙串、历史账本、任务编号、旧版数据目录、Chrome 扩展身份与通信路径。需要改变时先明确迁移方案并验证。可读取的本机历史不应要求用户再发一条消息。DeepSeek Key 只查余额，保留旧日汇总和自愿开启的转发，不恢复平台登录或关页补账。保留黑洞标识、无障碍降级、许可与署名。下一版本、排期、硬性性能上限、Intel 适配和公证计划均为 **待确认**。
