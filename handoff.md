# Start here · Agent Orbit

**English** · [简体中文](#简体中文)

Reviewed 2027-01-02 · v3.2.0 Build 38 is installed and published. Tag `v3.2.0` points to `1d28f08`. Later documentation commits leave the tag intact. See [status.md](status.md) for verified downloads and remaining live checks.

**Portability** — keep the six root documents together with the project. Some tools look for uppercase instruction filenames. On a case-sensitive filesystem, explicitly ask the agent to read this file and the lowercase [agents.md](agents.md).

The January 2 transfer ZIP is a snapshot. Its `Agent-Orbit/` folder holds these six files. Place them in the project root alongside the source only after comparing any newer copies. The separate `project-handoff/` folder is an optional Codex skill for other projects. For a fresh project, invoke `$project-handoff` in that project's workspace. The skill is independent of Orbit.

## First five minutes

1. Read [agents.md](agents.md) for the owner's workflow and boundaries. Reply in Simplified Chinese.
2. Check [status.md](status.md) for the verified baseline and open questions.
3. Match the user's current request to [project.md](project.md) and its acceptance checks.
4. Read [decisions.md](decisions.md) for the reasons behind existing behavior.
5. Check [design.md](design.md) for UI values, motion, and visual tests. Follow its source links for the component you are changing.

**First action** — verify the intended checkout and preserve existing work before editing.

```sh
pwd
git rev-parse --show-toplevel
git status --short --branch
git log -1 --oneline
```

The designated Mac checkout is `~/Documents/AgentIsland`. On another machine use the owner's selected project root. Compare [Info.plist](Info.plist) and the [Chrome manifest](Browser/GeminiBridge/manifest.json) with [status.md](status.md). If history is unavailable, state that explicitly. Never reset a newer checkout to match this note.

**Current state** — Build 38 replaced Build 37 on the owner’s Mac. Settings, previous samples and hourly usage were checked after launch. Companion 1.4.4 is unchanged. Keep private backups in ignored `build/v3.2-b{35,37,38}/upgrade-*/` directories out of commits, cleanup and packages. Check the [release](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/tag/v3.2.0) against its tag before making a new build.

**Local review** — [Acceptance](project.md) · [Test evidence and live gaps](status.md) · [Implementation choices D34–D48](decisions.md) · [Layout](design.md)
1. **`T1` Project / Repository Attribution** — "By Project" token, cache-hit, active-time, and contributing-agent breakdown from existing local `cwd`/workspace logs.
2. **`T2` Subscription Value & Smart Routing Advisor** — auto-detected US reference fee, local override, four calendar ranges, shared Google fee, all tokens at regular text output rates and quota-based recommendations.
3. **`T3` Session X-Ray & Parallel Swimlane Timeline** — on-demand per-turn context inflation / cache-miss curve + 24h/7d multi-agent parallel timeline.
4. **`T4` Runaway Token & Context Guard** — configurable local alert thresholds (turn spike, context %, low 5h quota, sustained burn) with cooldowns (alert only, never kills processes).
5. **`T5` Centralized Multi-Agent Approval Inbox** — top-of-Tasks queue in Window aggregating concurrent desktop AX + `orbit-task --wait` requests with keyboard triage (`⌘↩` / `⌘⌫`, strictly explicit user-triggered).
6. **`T6` Privacy-Safe Shareable Recap Card Generator** — Recap below Rankings. Choose 7 days, 30 days, a year or all history, then export a character poster or a chart without names or paths. Read local Git on entry and range change. Export counts only by choice. Rank up to five logos by tokens.

**Build 35** — First launch requires a local nickname and one of 13 avatars. Edit them at the top of the Window sidebar. [Illustration credits](Assets/Recap/Credits.txt) remain with the app. The owner confirmed publication rights in D48.

**Build 37** — [Pulse Galaxy](Sources/PulseStage.swift) is below Recap. All four compact modes open it full screen. Check notch banners in the embedded view. In full screen check outward red permission and yellow question branches, red/yellow fault lines, green review targets and Esc with a draft. Preview fixtures live in `build/verification/v37/` and `build/v3.2-b37/Pulse-Galaxy.mp4`. Keep the label “API price” throughout the app. No rate table, calculation or source in the interface.

**Build 38** — See [resource checks](status.md) before comparing usage. Run `bash verify.sh --profile --edge --rates` for 120 rate changes with detail open. Recheck context updates, memory clicks, language changes at fixed totals and hidden-window drawing. The synthetic gallery is in `build/verification/v38/`.

**Next** — Review the local build with the owner. Prioritize project totals on real logs, live quota age, session coverage, desktop button validation and minimized alerts. Do not execute a real decision for the user. For changes, run `bash test.sh --ax && bash verify.sh` in a graphical Mac session. The optional `bash verify.sh --profile --workspace --review` adds three report cycles. Wait for sign-off and explicit authorization before any further installation, push or release.

For an assigned change, start with the narrowest applicable check in the [test guide](docs/Development.md). Native UI tests need macOS. Report anything you could not verify. At a milestone, synchronize the five records listed in the [handbook](agents.md#milestone-closeout). Change the handbook only if working rules change.

## 简体中文

2027-01-02 复核 · v3.2.0 Build 38 已安装并发布，标签 `v3.2.0` 指向 `1d28f08`，后续文档提交不移动标签。[下载验证及剩余实机核对](status.md#简体中文)。

1. [agents.md](agents.md#简体中文) 用户偏好、工作流程和红线。默认简体中文沟通。
2. [status.md](status.md#简体中文) 已完成、正在进行、卡点和待确认项。
3. [project.md](project.md#简体中文) 本次需求对应的目标、验收标准和保护项。
4. [decisions.md](decisions.md#简体中文) 重要决定、原因与被替代的方案。
5. [design.md](design.md#简体中文) 字体、颜色、布局、交互和视觉验收。

**接手第一步**　运行上方四条只读命令，确认工作目录、Git 根目录、现有改动和最新提交。用户原机使用 `~/Documents/AgentIsland`。换环境后以用户指定的项目为准，核对应用和扩展版本。新工作区若有更晚的改动，先核实，不回退。

**当前状态**　Build 38 已在用户 Mac 上覆盖 Build 37，打开后核对了设置、历史记录和分时用量。扩展仍为 1.4.4。私有备份在被忽略的 `build/v3.2-b{35,37,38}/upgrade-*/`，不得清理、提交或打包。下次构建前对照[发行页](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/tag/v3.2.0)核实标签。

**本地验收**　[验收标准](project.md#简体中文) · [测试证据与实机缺口](status.md#简体中文) · [实现取舍 D34–D48](decisions.md#简体中文) · [界面尺寸](design.md#简体中文)
1. **`T1` 按项目 / 代码仓库归因统计**：复用现有本地会话日志中的工作目录字段，在主窗新增「按项目看」Token、缓存命中率与参与 Agent 拆解。
2. **`T2` 订阅回本率 & 智能派单建议**：检测套餐并预填美国月费，可在本机覆盖。四档日历区间，全部已记录 Token 按常规档文本输出单价折算，两个 Google 客户端共用月费。保留额度与排行榜派单建议。
3. **`T3` 会话解剖台与并行泳道时间轴**：按需展开单次会话的逐轮上下文膨胀 / 缓存失效曲线，以及 24h / 7d 多 Agent 并行泳道时间轴与重叠节省时长。
4. **`T4` Token 暴走 / 死循环熔断预警**：在设置中配置单轮暴涨、上下文阈值、低额度与持续高消耗预警规则（带冷却时间，仅提醒并跳转原端，绝不强杀进程）。
5. **`T5` 多 Agent 集中式待处理收件箱**：主窗「任务」页顶部汇总全部并行挂起的桌面端权限弹窗与 `orbit-task --wait` CLI 钩子提问，支持键盘快捷键逐条处理（严格仅限用户显式点击/按键，严禁自动代批）。
6. **`T6` 一键脱敏战报卡片生成器**：排行榜下方独立入口，近 7 天、近 30 天、近一年、全部。角色海报或图表可复制或保存，隐去人名、路径和账号。进入和切换区间自动读取本机 Git，导出需勾选。按用量展示至多五个图标。

**Build 35**　首次启动必选 13 款头像之一并填本机昵称，独立窗口侧栏左上角可更改。[插画署名](Assets/Recap/Credits.txt) 随包保留。项目方已确认公开分发权限，见 D48。

**Build 37**　战报下方新增[脉冲星河](Sources/PulseStage.swift)。四个小界面均可直达全屏。复核普通窗口刘海提醒。全屏检查授权红、提问黄、分支外延、故障主线红黄交替、点击绿灯验收和带草稿按 Esc 返回。模拟预览在 `build/verification/v37/` 和 `build/v3.2-b37/Pulse-Galaxy.mp4`。应用统一标为「API 价格」，界面去掉单价表、算法与来源。

**Build 38**　先读[性能记录](status.md#简体中文)。用 `bash verify.sh --profile --edge --rates` 测试展开详情时连续 120 次速率变化。复核上下文、内存点击区、数值不变时的语言切换和隐藏停绘。模拟图在 `build/verification/v38/`。

**下一步**　与用户核对本地构建，优先检查真实日志项目合计、额度时效、会话覆盖、桌面按钮复核与最小化预警。不得替用户执行真实审批。改动后在 Mac 图形会话执行 `bash test.sh --ax && bash verify.sh`，另可用 `bash verify.sh --profile --workspace --review` 追加三轮报表测试。后续安装、推送或发布均需用户验收并明确授权。

**换环境**　请随项目带走最新六份文件。1 月 2 日的便携包是一次快照。`Agent-Orbit/` 中的六份文件应与目标项目根目录对照合并，请勿覆盖更新的版本。`project-handoff/` 是独立技能，换一台使用 Codex 的电脑时可将该目录放入个人技能目录。新项目在其自己的工作区调用 `$project-handoff`，无需复制星轨的具体决定。部分工具只查找大写的 `AGENTS.md`，区分大小写的环境可能不会自动加载本项目的小写文件。可以直接把下面这段话发给新 AI。

> 先读项目根目录的 handoff.md，按顺序读完另外五份文件。核对当前目录、版本和未提交改动，再处理我这次给你的任务。未知信息标注“待确认”。重要工作完成后同步五份记录，只有工作规则变化才修改 agents.md。
