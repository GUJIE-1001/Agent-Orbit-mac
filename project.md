# Agent Orbit · Product brief

**English** · [简体中文](#简体中文) · [Start here](handoff.md) · [Feature matrix](docs/AgentCapabilities.md)

Reviewed 2027-01-02 · v3.2.0 Build 38 passed the upgrade and public download checks. Preserve the same data locations, five modes and 13 illustrated choices. See [status.md](status.md).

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

## Local acceptance · v3.2 Standalone Window Power-Up (`T1`–`T6`)

Accepted by the owner on 2027-01-02 to differentiate the Standalone Window as an on-demand multi-agent review, attribution, triage, and guardrails workspace while keeping all four compact HUD modes (`Notch / Floating Orb / Edge Dock / Menu Bar`) glanceable and keeping closed-window overhead at zero.

| Task | Acceptance criteria & data boundaries |
| --- | --- |
| **T1 · Project / Repo Attribution** | Group local token usage, weighted cache hit rate, active duration, and participating services by normalized local workspace/repository path from existing logs (`Claude Code`, `Codex`, `Antigravity`, `OpenCode`, `Cursor`, `Gemini CLI` where exposed). Put sessions without a verifiable path under `Unassigned` (never invent paths). Project sums reconcile with service totals with zero double counting; drill-down filters cleanly; zero idle scanning when Window is closed. |
| **T2 · Subscription Value & Smart Routing Advisor** | Use a current, identifiable personal plan to suggest a US monthly fee. A manual local fee takes precedence until cleared. Offer this week, this month, this year and all time. Count every token once at the identified model’s standard text output rate for ordinary contexts. Use a named reference when model evidence is missing. Label the amount “API price” without displaying rates, source or method. With an available fee, show difference and multiple. Keep missing readings blank. Combine live remaining 5h/7d quotas + reset countdowns + cached `RankingStore` category scores into a concise routing suggestion pill in Window Overview without adding extra network requests. |
| **T3 · Session X-Ray & Parallel Swimlane Timeline** | Clicking a task/session opens a lazy on-demand inspector plotting per-turn context fill % alongside cache-hit vs cache-miss spikes (highlighting bloat / `/compact` points; never fabricating missing context). In Window Tasks, offer a 24h / 7d horizontal swimlane timeline showing concurrent multi-agent runs and computed wall-clock overlap ("parallel time saved"). Release detailed turn payloads immediately when closing the inspector. |
| **T4 · Runaway Token & Context Guard** | Provide independently toggleable, user-adjustable thresholds in Settings (single-turn token spike, context fill %, low 5h quota %, sustained high `tok/min` duration) evaluated on existing live events with per-rule cooldowns (no extra polling timers). Deliver deduplicated alerts through Notch / Edge / Menu Bar / Orb / minimized-Window floating banner with one-click jump to the client — never kill client processes or auto-cancel tasks. |
| **T5 · Centralized Multi-Agent Approval Inbox** | Add a top-of-Tasks Inbox section in Standalone Window aggregating all concurrent pending desktop AX permission prompts, Codex questions, and `orbit-task --wait` CLI hook requests across all running agents. Support focused-window keyboard triage (`↑/↓` select, `⌘↩` Allow/confirm, `⌘⌫` Deny) and inline reply pills. Strictly explicit user action only; resolving an item immediately clears its pending badge across all compact modes and prunes stale requests. |
| **T6 · Privacy-Safe Shareable Recap Card** | Add an Export / Copy Recap Card action in Standalone Window rendering a Retina PNG card (`7 days` / `30 days` / `Past year` / `All time`) in any of the 4 global themes (`Liquid Glass / Light / Dark / Warm`) with totals, streak days, top model/service mix, cache hit rate, optional ROI multiple (only if user opted in), and a mini 3D Optical Crystal Skyline or HeatMap. **Strict privacy sanitization by default**: never render project directory names, task titles, emails, org IDs, or prompts. Release offscreen buffers immediately after export. |

### Build 38 acceptance

For the v3.2.0 release, check the installed settings, prior SQLite rows and hourly usage after refresh. Mount the DMG and verify its signature, application link and 26 illustrations. Publish the Apple silicon DMG, companion 1.4.4 and checksums, then recheck the public downloads. The bilingual README uses synthetic data.

Compare against Build 37 with identical synthetic workloads. Preserve the five modes, response times, animation targets, language switching, report amounts and missing values. Check cold and warm summaries, changing providers and daylight saving transitions. Measure CPU time and physical footprint separately for rate changes, report cycles and tab switches. Check actual Metal presentation times and hidden-window behavior. Keep the installed version and private data intact.

### Build 37 acceptance

- Match shared local folders across tools. Where a client declares a project root, group descendants under the closest trustworthy root. Keep unrelated same-name folders separate. Never infer a new project from a first sighting.
- The four compact modes show today’s API price below the local count. Use the same price basis across all views. Keep Google quota pools separate. Share Gemini’s plan, override and API rates with Antigravity and deduct their shared fee once. Keep actual account charges separate from the comparison.
- [Pulse Galaxy](Sources/PulseStage.swift) goes below Recap. Display today’s totals, active clients and output. Support embedded and full screen, direct entry from each compact surface, and return to the previous mode. Use only observed activity in production. Stop rendering when hidden.
- The embedded galaxy uses the standard notch banner. Only full screen shows in-scene alerts. In full screen, extend curved filaments into the agent’s quadrant to a second beacon. Permission uses red and questions use yellow. Keep the core and supply line blue. Flash only the affected agent and its line red and yellow on a confirmed failure or fresh zero quota. Keep completed agents pulsing green until exit or review. Clicking a green light opens the corresponding work. Require an explicit action, verified controls and a current request. Allow opt-in CLI replies and a single verified Codex question. Keep ambiguous requests available for manual review. Return to the client on explicit completion review.
- Recap is below Rankings. Show model, peak day, most active project by tokens and achievements for the selected period. Offer 13 character posters and a four-theme chart. Keep Git and monetary details opt-in for exports. Never include a nickname, raw model string, project name, remote URL or author address in the image.
- Count participating project folders separately from new local repositories with an attributable first root commit. On Recap entry and period changes, check local GitHub tracking branches for unique personal commits and repositories. Mark incomplete results. Cancel obsolete work. No network sync or periodic scans. Display up to five distinct logos supported by positive usage in the period, ranked by tokens.
- A first launch requires one of the 13 avatars and a local nickname. Cancel leaves it incomplete. Test editing, persistence and cancellation after setup. The owner-supplied GPT avatar stays intact. The three early illustrations are excluded.

### Shared checks

- Compare Projects with the same local services and time span, including Unassigned. Account history stays separate. Changing the service or period must reset drill-down. Missing time, usage or quota stays unavailable.
- Check Value with and without a monthly fee, incomplete model coverage and missing ranking data. The advisor reads an existing local ranking cache. A suggestion never starts a task.
- Close an inspector, switch tabs and hide the window during a read. Drop the temporary result and cancel outstanding analysis. Test overlap with nested runs and three simultaneous services.
- Test five alert destinations, concurrent requests, stale clicks and held keys. Opening a client leaves the source request unresolved. A question requires a separate answer. Confirm the export with and without an optional multiple, using a private test pasteboard and synthetic identifiers.

**Intentionally out of scope** Do NOT turn Agent Orbit into a built-in chat client / proxy IDE wrapper, and do NOT add cloud account sync or background LLM analysis. Keep the app local-first, privacy-clean, and lightweight.

## Protect across upgrades

- Preserve the bundle ID `local.clearlove.AgentIsland`, preferences, Keychain entries, usage history, task identifiers, historical DeepSeek daily totals, and the original Agent Island data paths. Keep the Chrome extension identity, native host registration, and bridge compatible. Changing any of these requires an explicit migration plan and verification.
- Keep local history available without a new prompt, paid request, or browser extension when the source provides it. A DeepSeek key reads the balance only. Do not restore the retired platform sign-in or closed-page billing path. Retain the opt-in relay boundary and never count browser status as a billing feed.
- Preserve the black-hole identity, accessibility fallbacks, source attribution and licenses. No release promises for unconfirmed providers, memory ceilings, next version, timeline, Intel support, or notarization. These remain **待确认** until supported by evidence or an explicit decision.

## 简体中文

2027-01-02 复核 · v3.2.0 Build 38 已通过覆盖安装和公开下载核验。保留数据位置、五种形态与 13 套插画。[核验记录](status.md#简体中文)。

**目标**　让同时使用多个 AI 客户端的 Mac 用户快速知道剩余额度、哪些任务需要处理、Token 花在了哪里。程序要适合长期常驻。当前为 Apple 芯片、macOS 14 及以上，原生 Swift/AppKit，Chrome 组件可选。[十二家服务的支持边界](docs/zh-CN/AgentCapabilities.md)按具体产品和数据源判断。

**验收**

1. 新用户只看到本机识别、已连接或有记录的服务。排序优先进行中的任务，其次运行中的客户端，再到历史服务，组内按最近活动排列。关闭窗口不应误停独立任务。
2. 刘海首屏最多三张卡，拖拽、滚轮和触控板均可切换。保留右下趋势预览与顶部加号提示。概览只展示可确认的套餐额度、余额或暂无数据。
3. 四种形态各有布局。边栏闲置缩为可见凸边并带黑洞悬停彩蛋，移出自动收起，长速率自动分行；菜单栏随活跃服务动态切换图标；独立窗口最小化或隐藏时用非激活浮窗与 Dock 角标提醒。中英文分别验证。
4. 按来源逐项核对完成、异常、权限、问答，以及 Claude Code 进程级状态与 Gemini CLI 实时任务。取消和补录不发完成通知。用户主动点击支持桌面端原地允许/拒绝与自愿接入的 `orbit-task --wait` CLI 钩子审批/回复；无反写接口的工具一键直达原应用。
5. 同一服务合并多来源，重复回放、压缩归档或恢复不增加总数，已删旧会话通过本机归档保留历史小时汇总，缓存命中只计一次。运行中优先单次真实计时 `tok/s`，其次近 60 秒总消耗 `tok/min`、重置倒计时与动态黑洞。待处理请求优先。
6. 热力图核查首末日、闰日、时区和悬停日期。榜单保留来源、日期、可用的评分区间和失败时的有效缓存。性能改动需同场景比较收起、活跃、反复切页和回收后的读数。具体入口见上表和[开发指南](docs/zh-CN/Development.md)。

**本地验收（`v3.2` 主应用程序深度增强 · `T1`–`T6`，2027-01-02 用户拍板）**
1. **`T1` 按项目 / 代码仓库归因**：从现有本地日志提取项目路径（无路径统一归「未归类」不臆造），主窗展示各项目 Token、缓存命中率与参与 Agent，与服务总量严格对账、不重复计数。
2. **`T2` 订阅回本率 & 智能派单建议**：识别个人方案，自动参考美国月价，允许本机覆盖，清空恢复自动。本周、本月、今年、全部按已识别模型常规档文本输出价覆盖所有本机用量，未知型号采用指定参考模型。只显示「API 价格」和金额，去掉单价表、来源与折算说明。有月费时显示差额和倍数，缺读数留空。打通实时剩余额度、重置倒计时与排行榜给出轻量派单建议，零额外联网。
3. **`T3` 会话解剖台 & 多 Agent 并行泳道**：点击会话按需展开逐轮上下文膨胀曲线与缓存失效点（提示 `/compact` 时机，缺失数据不伪造）；任务页增加 24h / 7d 多端并行泳道与重叠省时统计；关闭即释放内存。
4. **`T4` Token 暴走 / 死循环熔断预警**：设置内可独立开关与调节单轮暴涨、上下文阈值、低 5h 额度与持续高 `tok/min` 规则，复用现有事件流与冷却机制发提醒并跳转原端，绝不强杀进程。
5. **`T5` 集中式待处理收件箱**：主窗任务页顶部汇集全部并行挂起的桌面端权限弹窗、Codex 提问与 `orbit-task --wait` CLI 钩子请求，支持聚焦主窗键盘批处理（`↑/↓`、`⌘↩` 允许、`⌘⌫` 拒绝），严格仅限用户显式操作且与小形态待处理角标实时同步。
6. **`T6` 一键脱敏战报卡片生成器**：支持近 7 天、近 30 天、近一年、全部及 4 套全局主题离线渲染高清 PNG 战报卡（复制或保存），默认严格剔除项目名、任务标题、邮箱与组织标识，导出后立即释放离屏缓冲。

**Build 38 验收要点**

v3.2.0 升级刷新后核对偏好、原有 SQLite 行和分时用量。挂载 DMG，验证签名、应用程序快捷方式与 26 个插画文件。发布 Apple 芯片 DMG、扩展 1.4.4 和校验文件后重新核对公开下载。中英 README 使用模拟数据。

使用相同模拟负载与 Build 37 对照。维持五种形态、响应速度、动画目标、双语切换、报表金额与缺失值。检查首次与重复统计、服务变化和夏令时切换。分别记录速率变化、报表循环和切页的 CPU 时间与物理内存，检查 Metal 实际呈现帧和隐藏停绘。保留现有安装与私有数据。

**Build 37 验收要点**

- 不同工具访问同一目录合并统计。子目录优先归入最近且可信的明示项目根，同名异址分开。首次见到目录不能证明新建。
- 四种小界面在今日用量下方显示「API 价格」，各视图口径一致。Gemini 与反重力共用会员方案、月费覆盖与同模型价格，合并时只扣一次月费。额度独立，实际消费单列。
- 战报下方新增[脉冲星河](Sources/PulseStage.swift)，显示今日汇总、活跃客户端及输出。支持内嵌和全屏，四个小界面直接打开全屏，退出回原形态。正式版只用真实活动，隐藏停止渲染。
- 普通窗口沿用刘海浮窗，仅全屏显示场景提醒。由节点向同一象限延伸弯曲的光丝，末端点亮第二个小球。授权用红色，提问用黄色，恒星和主线保持原色。确认失败或有效额度归零时，对应节点及主线红黄交替。完成后绿灯持续跳动，点击光球返回原端验收，退出全屏清除绿灯。只在用户显式操作、控件可核验且请求仍有效时执行。支持主动接入的 CLI 和可核验的 Codex 单题回答。不确定时保留人工检查入口，点验收再返回原端。
- 排行榜下方独立战报显示主力模型、峰值日、用量最高项目和成就。13 款角色海报及四主题图表可选，金额和 Git 数据需主动勾选才导出。昵称、原始模型文本、项目名、远端地址和作者邮箱不得入图。
- 参与项目按目录统计。进入战报和切换周期后，仅从本机 Git 自动核对个人最早根提交的新仓库、GitHub 跟踪分支可达的本人提交和不同仓库数。部分结果须注明，取消过期请求，不联网、不定时扫描。按区间内实际正用量降序排出至多五个不同图标。
- 首次启动必选头像并填写本机昵称，退出保留未完成状态，验证编辑、取消与持久化。GPT 使用用户原图，弃用最初三张方图。

**共用检查**

- 按相同服务、时段核对本机账本与项目合计，包含未归类，账号历史单独保留。切换服务或时段后退出下钻。缺失的时长、用量、额度留空。
- 覆盖月费填写与移除、模型计价不全和榜单缓存缺失。建议只读已有缓存，不自动派单。
- 读取途中关闭详情、切页或隐藏窗口，应取消分析并释放临时结果。用嵌套区间和三服务并行复核重叠时长。
- 覆盖五种预警入口、并发请求、旧点击、长按按键。跳转原端保留未解决请求，问题需单独回答。用模拟标识和独立测试剪贴板检查战报及倍数开关。

**刻意不做红线**　不做内置聚合聊天框 / 代理套壳 IDE，不做云端同步或后台大模型分析，守住轻量本地优先架构。

**保护项**　保留应用标识、偏好、钥匙串、历史账本、任务编号、旧版数据目录、Chrome 扩展身份与通信路径。需要改变时先明确迁移方案并验证。可读取的本机历史不应要求用户再发一条消息。DeepSeek Key 只查余额，保留旧日汇总和自愿开启的转发，不恢复平台登录或关页补账。保留黑洞标识、无障碍降级、许可与署名。硬性性能上限、Intel 适配和公证计划均为 **待确认**。
