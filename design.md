# Agent Orbit · Design system

**English** · [简体中文](#简体中文) · [Visual references](docs/images/v3.1/) · [Start here](handoff.md)

Reviewed 2027-01-02 · Public [v3.2 previews](docs/images/v3.2/) use synthetic data and a dark backing for glass. Both README covers were verified after release. The 644 × 506 profile and 936 × 612 window are unchanged. Compact previews show v3.1. Dimensions are AppKit points unless marked as pixels.

## Visual identity

The black hole is the product mark, the idle animation, and the path back to the main window. The [app icon](Icon.swift) and [orbital artwork](OrbitArt.swift) are generated at build time. [IdleNotch](Sources/IdleNotch.swift) adds the currently running services and active tasks once per service. Never fill unused positions with installed but idle clients. [OrbitGlyph](Sources/OrbitGlyph.swift) provides the small monochrome mark. Use [existing service icons](Assets/README.md) and SF Symbols for controls.

Only the notch needs a seamless transition out of black. The edge dock, menu panel, and main window use evenly tinted glass. Keep their layouts distinct. Check against white content as well as a dark desktop.

## Typography

[IslandView.label](Sources/IslandView.swift) uses `NSFont.systemFont` for text and `NSFont.monospacedDigitSystemFont` when tabular digits are requested. macOS selects the actual faces and Chinese fallback. No fixed third-party font is specified. The label helper vertically centers text and truncates at the tail.

| Role / 用途 | Size and weight / 字号与字重 |
| --- | --- |
| [Window](Sources/Workspace.swift) page title / 主窗标题 | 24 semibold |
| [Window overview](Sources/WorkspaceHome.swift) daily total / 今日总量 | 32 medium, 26 medium for more than 12 formatted characters |
| Service title / 服务名 | Notch up to 17 semibold, scaled in 0.5 pt steps · Window card 16 semibold · Menu row 13.5 semibold |
| Notch quota / 刘海额度数字 | 33 regular with two windows, 39 regular with one · % sign 15 medium |
| Notch caption and reset / 额度标题与重置 | 12.5 medium · 11 regular |
| Menu summary / 菜单栏概览 | Header 15 semibold · Daily total 29 semibold · Bottom navigation 12 semibold |
| Tasks / 近期任务 | Title and count 12.5 medium · Average 10 medium |
| [Dock](Sources/EdgeDock.swift) / 边栏 | Mini caption 10.5 semibold · Mini rate 9.5 · Expanded percentage 12.5 bold, 10.5 for long captions |

Keep counts, suffixes, and units readable. Exercise `960k tok/min`, long plan names, and both languages. Shorten the number before dropping the unit.

## Color and materials

The base palette lives in [IslandView](Sources/IslandView.swift), the glass layer in [OrbitGlass](Sources/OrbitGlass.swift), and service accents in [EdgeDock](Sources/EdgeDock.swift). Alpha values indicate opacity.

| Role / 用途 | Value |
| --- | --- |
| Primary / 主文字 | `#FFFFFF` |
| Secondary / 次文字 | `#E9EFFB` at 94% |
| Muted / 辅助文字 | `#DBE6F7` at 84% |
| Divider / subtle fill / 分隔与浅底 | `#FFFFFF` at 14% / 7% |
| Primary accent / 主强调 | `#70E6DC` |
| Attention and low quota / 待处理与低额度 | `#FFCA7D` |
| Exhausted edge ring / 耗尽圆环 | `#FF6978` with an exclamation mark |
| Glass tint / 玻璃底色 | 4-layer macOS 26 Liquid Glass: `NSGlassEffectView(.clear)` + `tintColor` `#07101C` 14% + G3 continuous curvature + directional top-leading rim (`#FFFFFF` 40% → shadow `#000000` 11%) + final `#050C17` 17% smooth frost (`52%` on macOS 14–15, `86%` with Increase Contrast) |
| Global themes / 全局配色方案 | `Liquid Glass` (default translucent, `#68E3D8` mint); `Light` (Metricable/Wattbank `#F4F6FA` canvas, elevated `#FFFFFF` cards, `#111827` ink, `#2563EB` cobalt accent, `#16A34A` running green); `Dark` (SUBLY/Zigma matte `#111214` graphite canvas, `#1A1C20` cards, `#F4F5F7` ink, `#EE7852` coral-terracotta focal accent, `#F3CC56` gold, `#34D399` emerald); `Warm` (Agri Farm peach `#F5E3D6` → warm cream `#F6F5F0` → sage `#DDF3DC` ambient canvas, crisp `#FFFFFF` cards, `#161A17` ink, `#3DA62B` botanical green & `#E06D2B` harvest orange). Both `Light` & `Warm` tint monochrome white logos to dark ink and use `.aqua` appearance. |
| Reduce Transparency / 降低透明度 | Opaque `#17202A` in glass panels |
| Window secondary cards / 主窗次级内面板 | In `Liquid Glass`: grain-free silky `#0A1322` 14% smooth frost + whisper top-down glass sheen (`#FFFFFF` 4.5% → clear) + directional `0.9 pt` rim, concentric radius 16 |
| Notch transition / 刘海渐变 | Black → `#020306` 95% → `#090D14` 70% → `#10151F` 49% → `#181D28` 43% |

**Service accents & official icons** — OpenAI `#71D8CB` · Claude `#FFA779` · Gemini, DeepSeek, Doubao `#78ABFF` · Antigravity `#9CA6FF` · MiniMax `#FF91A9` · Qwen and GLM `#B09AFF` · Kimi, Grok, and Cursor `#E2EFFF` · Hermes `#FBBF24` · OpenClaw `#F87171` · OpenCode `#5EEAD4` · Copilot `#7DD3FC` · WorkBuddy `#01C886` · default mint. All services use official bundled transparent PNG logos (`Assets/*.png`, scaled to 96 px at build time; monochrome marks render as templates in the macOS menu bar while colored brand marks keep their original colors).

On macOS 26, use the system clear `NSGlassEffectView`. Earlier supported macOS versions use `NSVisualEffectView` with `hudWindow` material at 0.72 opacity behind the tint. Reduce Transparency removes the backdrop. The notch uses its own gradient, which becomes opaque under that setting.

## Layout and interaction

Sizes come from [Controller](Sources/Controller.swift), [Presentation](Sources/Presentation.swift), [Panel](Sources/Panel.swift), and [Workspace](Sources/Workspace.swift). Window dimensions are bounded by the available screen.

| Surface | Geometry | Behavior |
| --- | --- | --- |
| [Notch](docs/images/v3/notch.jpg) | Compact width = cutout + 180. Overview width = min(screen width − 12, max(796, cutout + 560)), height = top + 310. Shoulder / bottom radius is 10 / 14 compact, 20 / 36 expanded, 15 / 25 for banners and settings. | [Card strip](Sources/ServiceStrip.swift) has 28 side insets and up to three columns. Swipe, scroll, or drag with snap. Top-right always displays Memory; live `tok/s` / `tok/min` renders in a dedicated footer capsule between stacked Today total and the 7-day sparkline. Settings omits the top-bar black hole shortcut to clear the physical notch. Hover **+** for 0.32 s to see “Manage services”. |
| [Edge dock](docs/images/v3/edge.jpg) | Idle sweeping meniscus handle 22 × 104; hover Black Hole teardrop peek 120 × 156; active single-ring host 64 × 132 (72 × 162 with stacked rate; hover 80 × 146 / 80 × 176). Rail 72 wide with 28 pt S-curves, hover detail 304, gap 18. Side overview up to 406 × 594. | Default right, adaptable to left. Exact-path `NSVisualEffectView(maskImage:)` spans the entire concave S-curve contour into the screen edge with zero seam. Stays active whenever any desktop agent is open; stays pinned beside both Dashboard and Settings without hiding. First-expanded rail includes compact Memory pill and Settings gear beside the overview chevron. |
| [Menu bar](docs/images/v3/menu.jpg) | Stage 1 compact card 364 × 176 (stretches live up to 272 pt under downward pull, radius 26, concentric inner card radius 12); Stage 2 full dashboard up to 364 × 544. | Status button morphs to upward chevron template icon while open, and back to active service logo when closed. Smooth 120 Hz real-`NSWindow` height + alpha slide-down open (`0.24s`), live trackpad stretch + smooth grow to Stage 2 (`0.28s`) with gesture-locked `listOffset = 0` so newest service always sits at the bottom on first glance; downward scroll reveals older services above, upward scroll stops cleanly at newest, and successive fresh upward swipes fold smoothly to Stage 1 (`0.22s`) then slide up into the menu bar (`0.18s`). |
| [Window](docs/images/v3/window.jpg) | Up to 936 × 612, G3 radius 26. 14 pt outer margin & 14 pt gutters: sidebar `r(14, 38, 168, h−52)`, header band `y=38, h=32` (`x=196...w−14`), `workBody` `r(196, 84, w−210, h−98)` matching sidebar bottom `h−14` to the pixel. Settings `528 × (top+342)` wrapped in a unified card. | Shared Dribbble Bento layout across all 4 themes: elevated active sidebar pill with 3 pt accent bar, idle Mac Memory top-right pill, card header icons & semantic status pills, Agri-Farm tinted running task cards with `进行中`/`ACTIVE` badges, proportional multi-segment activity bar + `%` shares, frosted Rankings row-2 segmented bar, and grain-free smooth `0.14` acrylic inner panels in Liquid Glass. Never steals focus/Space on fullscreen transitions; theme-matched minimize backing mitigates Dock Genie black frames. |
| Floating Orb | Idle 58 pt twinkling Black Hole sphere (`74 × 74` host); active/hovered modular 3-layer assembly `186 × 174` (left open dynamic C-arc capsule `r = 56`, half-width `17`, scaling from 34 pt single orb to 222° C-arc across 1–7 items + right `44 × 84` vertical telemetry capsule); hover detail `482 × 256`; persistent companion Orb beside unified `392 × 556` dashboard. | Freely draggable at `.floating` level. Retracts to the 58 pt Black Hole sphere when idle and all agents are minimized; activates automatically when any desktop agent window is visible on screen (highlighting that active agent) or a job/stream runs. Selected/active agent node glows with a refined C-arc-clipped multi-layer luminous ambient halo (no core connecting tail). Open C-arc uses exact-path `NSVisualEffectView(maskImage:)` in Glass (or solid theme fill in Obsidian/Dark/Light). |

## States and motion

- **Active** — keep the service logo and remaining limit visible. For a running task in the notch, show recent output → minute consumption → reset countdown → rotating black hole. Pending questions and permissions take priority. Separate context capacity from quota.
- **Quota** — prefer a valid five-hour limit, then weekly or another reported window. Show balance when available. On the dock, a positive balance at or below 10% uses gold. Exactly zero uses a full red outline, exclamation mark, and countdown if known. Missing values use a neutral track and a dash. Never use cumulative tokens as a stand-in. Ring strokes are 3.6 at radius ≥18, otherwise 2.6.
- **Timing** — notch growth 0.32 s, collapse 0.22 s, service snap 0.19 s. Edge dock uses edge-anchored `CASpringAnimation` + fade (`stiffness 340–360`, `damping 28–29`). [Idle orbit](docs/images/v3/orbit.jpg) period 9.6 s. Running fallback spin 3.6 s. Completion/error banners last about 6 s (hover pauses auto-dismiss on floating alerts), interactive approvals/questions up to 30 s before leaving a pending indicator. Respect Reduce Motion. Stop unnecessary animations when hidden.
- **Charts ([Heatmap](docs/images/v3/heatmap.jpg) & Optical Crystal 3D Skyline)** — Zero neon glow across all four chart types. Line uses a crisp 2.1 pt Bezier curve with subtle vertical wash and dashed reference gridlines; Bars pair rounded gradient columns with subtle full-height ghost slots. [Heatmap](Sources/Chart.swift) places Monday through Sunday in each week column using calm, desaturated theme-matched tonal ramps (glacial teal in Glass, slate-cobalt in Light, charcoal-terracotta in Dark, organic sage-to-forest in Warm); hovering any cell in an annual heatmap focuses its entire week column at 100% opacity while dimming all other columns to 24%. **3D Isometric Optical Glass Skyline** ([SkylineGrid](Sources/Chart.swift) + [skyline3D](Sources/UsageStyle.swift)) renders translucent chamfered glass / crystal prisms (glacial sapphire in Glass, clear cobalt crystal in Light, smoked amber quartz in Dark, celadon jade glaze in Warm) over an etched isometric glass baseplate with floor caustics, internal optical core spines, angled specular reflections, double-faceted crystal crowns, razor-sharp ridge edges, and diamond-cap `ChartProbe` hover readouts.
- **[Rankings](docs/images/v3/rankings.jpg)** — label the source and scoring method. Dots show scores and lines show available intervals. [Source dates and filters](docs/Rankings.md) must match the selected board. Use fictional names and scores in screenshots.

## Visual review

Run `bash verify.sh` in a graphical Mac session. Check bright and dark backgrounds, accessibility settings, both languages, narrow screens, long labels, and 0, 1, 3, 4, and 12 services. Recheck temporary-window return and dock alignment. Inspect rendered views alongside the running app. A layer capture cannot reproduce all system glass effects. Use only simulated data for public images.

### v3.2 Window · Build 38

- **Shared visual rules**: All six new Window surfaces (`T1` By-Project breakdown, `T2` Subscription ROI & Smart Routing pill, `T3` Session X-Ray curve & 24h/7d Parallel Swimlane Timeline, `T4` Runaway Guard settings & alerts, `T5` Centralized Approval Inbox, `T6` Shareable Recap Card) MUST reuse the existing 14 pt Laws of UX Bento grid, 4-theme semantic tokens (`Liquid Glass` grain-free `0.14` smooth acrylic, `Light`, `Dark`, `Warm`), dark-ink light-surface `OrbitGlyph` tinting, and glow-free editorial chart aesthetic.
- **Privacy & clarity**: `T2` displays “API price” beside the amount. Keep account billing separate. `T3` context/cache curves must render gaps honestly rather than interpolating missing turns; `T5` focused keyboard selection must show clear focus rings and never auto-trigger destructive actions; `T6` exported Retina PNG cards must fit cleanly without truncation in both languages and strip all private paths, titles, and account identifiers by default.

| Surface | Build 38 geometry and interaction |
| --- | --- |
| [Overview](Sources/RoutingAdvisor.swift) and [Token](Sources/WorkspaceReview.swift) | The two-line recommendation uses the 32 pt header when at least 160 pt remain. The Token selector starts at x=286 with Trends, Projects and Value. Place “API price” below today’s local count in compact modes. Value has a 340 × 32 period switch, then an 8 pt gap and a 32 pt refresh button on the right. Show totals, fee, signed difference and ratio. Use “Shared” on both active Google rows. Omit unit rates, sources, method and approximation marks. Project and [Value](Sources/WorkspaceValue.swift) rows are 49 pt high. Tap a project for contributing services, or a fee cell to edit it. |
| [Tasks](Sources/ParallelTime.swift) | List, 24h and 7 days share a 235 × 32 selector. Each lane uses 43 pt. The [inspector](Sources/TaskDetail.swift) fits within 588 × 468, up to 32 calls per page. Gaps remain visible. C marks recorded compaction. |
| [Alerts](Sources/GuardSettings.swift) and [Inbox](Sources/ApprovalInbox.swift) | Four settings rows with 31 × 18 switches. Press a value to edit it. The inbox displays two or three 46 pt rows, with a tinted focus ring and position indicator. Only fully visible quick replies can submit text. Use Reply for longer options. |
| [Profile](Sources/OrbitProfile.swift) | Two rows of 7 and 6 round avatars, one selection, a nickname of 1–20 characters and explicit confirmation. Click the top-left identity to edit. Thumbnails are decoded at up to 160 px. |
| [Recap](Sources/WorkspaceRecap.swift) | A 152 × 34 sidebar item below Rankings at y=252. Services begin at y=363. A 385 × 32 period switch controls 7 days, 30 days, past year or all time. Preview and export occupy the left 43%. The right shows two rows of seven choices, highlights and automatic local Git progress. Place up to five distinct, usage-ranked logos at the lower left of the card. |
| [Pulse Galaxy](Sources/PulseStage.swift) | Sidebar at y=290. A dark star field fills the right pane at (196, 38), 726 × 560 pt. Upper right shows today’s tokens, API price, live speed when known and a 32 pt full-screen toggle. Drag to rotate and double-click to reset. Esc restores the previous surface. The sidebar and four compact shortcuts share a spiral star icon. The embedded scene leaves all notifications to the standard notch banner. |
| [Live signals](Sources/PulseSignal.swift) | In full screen a 17-strand branch extends into the parent’s quadrant over 0.42 s. A second beacon anchors floating actions on a soft scrim, 184 pt wide for permissions and 204 pt for editable questions. Red means permission, yellow means question. Both leave the central pulse and main link blue. Collapse without granting or cycle through pending requests. Only Send submits a reply. Preserve drafts by request when leaving and returning. |
| [Status lights](Sources/PulseScene.swift) | On failure, the affected stream and node alternate red and yellow over a 1.5 s cycle. A completed node pulses green every 1.26 s with no panel. Click the node or label to review. Reduced motion uses steady lights. |
| [Rendering](Sources/PulseSky.swift) | Cache the same star field for each viewport. Target 60 fps active on Metal, 30 in Low Power Mode, 10 idle, 6 in software. Reduce Motion checks data twice per second without continuous animation. Stop drawing when hidden. |
| [Posters](Sources/RecapPoster.swift) | A 540 × 960 canvas exports at 1080 × 1920. Type in the top-left margin, show the selected period, then place dates, totals, milestones and model logos over a lower fade. Use only one full background at a time. Optional API price, 30-day multiple and Git counts start hidden. |
| [Chart](Sources/RecapCard.swift) | Independent palette control. The 680 × 364 card renders at 1360 × 728 pixels. Align the heatmap to Monday. Keep one cell per day through a full leap year and label grouped cells for longer histories. The monthly multiple starts hidden. |

The 72 pt rail uses an 80 pt backing image when its detail card is open. The extra pixels are transparent. Check both edges, the hover bridge and the card fade. Only the 16 pt status row changes on a rate update. The orb uses a 15 pt row. In the main window the memory click target follows its visible label. Pulse Galaxy draws text in small rectangles with the same type, positions and star field. Switching languages must update the totals even when the numbers stay fixed.

The local fixture suite renders all four themes in both languages at 936 × 612 and produces 32 chart variants plus 26 bilingual posters in `build/verification/v38/`. Layer captures do not include system compositing. Live appearance and accessibility settings remain **待确认**.

## 简体中文

2027-01-02 复核 · 公开的 [v3.2 预览](docs/images/v3.2/) 使用模拟数据，玻璃界面用深色衬底，发布后已核对中英首页首图。644 × 506 资料窗口与 936 × 612 主窗口尺寸沿用，小界面预览为 v3.1。尺寸单位为 AppKit 点，颜色使用 sRGB。

- **概览与 Token**　双行建议使用 32 点顶栏，至少需要 160 点宽。Token 分段控件从 x=286 开始，保留趋势、按项目、订阅。小界面今日用量下方显示「API 价格」。订阅的周期选择器为 340 × 32，右隔 8 点为 32 点刷新键。显示总量、月费、差额和倍数。两个 Google 客户端同时有用量时标「共享」。不展示单价、来源、算法或近似符号。项目与订阅行高 49 点。点项目下钻，点月费编辑。
- **任务**　列表、24 小时、7 天共用 235 × 32 分段控件，泳道行高 43 点。详情最大 588 × 468，每页最多 32 次调用。缺失留空，C 表示已记录的压缩。
- **预警与收件箱**　四行规则使用 31 × 18 开关，点数值编辑。收件箱显示 2–3 行，每行 46 点，以描边和序号标识选中项。仅完整显示的选项可直接提交，长选项需进入回复框。
- **资料**　7+6 两排圆头像单选，昵称 1–20 字符，主动确认后保存，侧栏左上角可改。缩略图最长边 160 像素。
- **战报**　排行榜下方 y=252，入口 152 × 34，服务从 y=363 开始。周期选择器 385 × 32，近 7 天、近 30 天、近一年、全部。左侧 43% 预览与导出。右侧两排各七个选项，另有个人纪录和本机 Git 自动读取进度。卡片左下角按用量放至多五个不同图标。
- **脉冲星河**　侧栏 y=290，深色星空铺满右侧 (196, 38) 起的 726 × 560 点。右上为今日用量、API 价格、有读数时的速度和 32 点全屏键。拖动旋转，双击复位，Esc 回原界面。侧栏和四个小界面共用旋臂星形图标。内嵌星河的通知走普通刘海浮窗。
- **星河交互**　仅全屏从节点向同一象限延伸 17 股光丝，伸缩 0.42 秒。授权红、提问黄，中央恒星与主线保持原色。小光球旁用柔和暗底托住文字，授权宽 184 点，可编辑提问宽 204 点。可收起、点球重开或切换请求，选择答案只填草稿，点发送才提交。中途退回窗口保留对应请求的草稿。
- **状态灯**　失败时对应主线和光球以 1.5 秒为周期红黄交替。完成后绿灯每 1.26 秒跳动一次，无额外弹窗，点球或旁边文字验收。减少动态时改为常亮。
- **绘制**　按视口缓存原星空。Metal 活跃目标 60 帧，低电量 30、空闲 10、软件绘制 6。减少动态时每秒核对两次数据，隐藏停绘。
- **竖版海报**　540 × 960 点导出 1080 × 1920 像素。左上留白排标题与周期，底部渐变放日期、用量、成就和模型图标。只缓存一张大图，金额、近 30 天月费倍数和 Git 数字默认隐藏。
- **图表**　主题独立选择。680 × 364 点画布导出 1360 × 728 像素。热图从周一对齐，全年含闰年每日一格，跨年长历史合并时标明每格天数。月度倍数默认隐藏。
- **局部绘制**　72 点侧栏展开详情时，底图只占 80 点宽，多余区域透明。复核两侧对齐、悬停通道与详情淡入。详情速率变化只重绘状态行，侧栏高 16 点，悬浮球高 15 点。主窗口的内存点击区跟随文字显隐。脉冲星河改用小块文字图层，字形、位置和星空不变。切换语言时，即使数值未变也要更新汇总文案。
- **本轮核查**　主窗 936 × 612，四主题双语渲染，32 张图表与 26 张双语海报位于 `build/verification/v38/`。图层捕获不含系统合成，真实桌面材质与辅助设置效果 **待确认**。

- **品牌与字体**　黑洞用于应用图标、待机星轨和临时主窗入口。待机只展示正在运行或有活跃任务的服务，按服务去重。文字跟随 macOS 系统字体，动态数字按需要使用等宽数字，中文由系统回退。字号、字重见上方 Typography 表。长数字优先缩写并保留单位。
- **材质**　仅刘海从纯黑渐变到玻璃。其他三种形态用均匀的 `#050D19` 68% 底色，增加对比度时为 86%，降低透明度时为不透明的 `#17202A`。macOS 26 使用系统透明液态玻璃，旧系统用 HUD 毛玻璃。白色窗口上也必须看清次文字、日期和筛选项。
- **刘海**　收起宽度为摄像头遮挡区加 180，概览常规宽度至少 796 并按屏幕约束，高度为顶部区域加 310。首屏三卡，横滑吸附，无翻页控件。顶部加号悬停 0.32 秒显示「管理服务」。右下留给趋势预览。
- **边栏**　默认右侧，保留延伸到屏幕边缘的尾部。最小态仅一枚圆环，悬停只膨胀，点击才展开。展开后箭头在栏内底部，打开概览时竖栏仍可见。悬停图标看详情，单击回对应客户端，黑洞进入主窗。圆环低于或等于 10% 用金色，耗尽用红圈和感叹号，有时间才倒计时。未知值不能画成耗尽。
- **菜单栏与独立窗口**　菜单弹层纵向布局，底部导航，最多固定三项读数。主窗左侧导航，四块概览保留今日趋势、额度环、最近任务和用量分布。临时打开后关闭回原入口。各区尺寸、间距与圆角见上方布局表。
- **交互与图表**　刘海展开 0.32 秒、收起 0.22 秒、卡片吸附 0.19 秒。待机公转 9.6 秒一圈，运行兜底黑洞 3.6 秒一圈。完成和异常约 6 秒，权限和问答约 10 秒后保留待处理标记。年度热力图一列一周、每天一格、月份在下，悬停看本地日期与用量。榜单分数用点，区间用线，展示图的模型、机构、分数全部虚构。
- **验收**　在 Mac 图形会话执行 `bash verify.sh`。对照真实系统玻璃效果，核查明暗背景、降低透明度、增加对比度、减少动态效果、中英文、长文本、小屏幕和 0/1/3/4/12 个服务。复查边栏定位、临时主窗返回、热力图首末周、闰年和夏令时。
