# Agent Orbit · Design system

**English** · [简体中文](#简体中文) · [Visual references](docs/images/v3.1/) · [Start here](handoff.md)

Reviewed 2027-01-02 · v3.1.0 (Build 33) release closeout: updated visual references to the 17 synthetic `docs/images/v3.1/` previews; all typography, 4-theme palette, grain-free acrylic frost, Dribbble Bento grid, column-focus HeatMap, and optical crystal 3D Skyline design specs remain unchanged from Phase 3h. Measurements are AppKit points and colors are sRGB.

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

## 简体中文

2027-01-02 复核 · v3.1.0（Build 33）发版收尾：已同步更新模拟视觉参考至 `docs/images/v3.1/`（17 张全场景预览）；字体、全局 4 套主题、无颗粒 `0.14` 轻磨砂、Dribbble Bento 14 pt 网格、年度列聚焦热力图与半透明光学玻璃/琉璃 3D 天际线规范均沿用 Phase 3h 无变更。上方双语数值表是统一查阅入口。单位为 AppKit 点，颜色使用 sRGB，百分比表示不透明度。没有源码依据的值标为 **待确认**。

- **品牌与字体**　黑洞用于应用图标、待机星轨和临时主窗入口。待机只展示正在运行或有活跃任务的服务，按服务去重。文字跟随 macOS 系统字体，动态数字按需要使用等宽数字，中文由系统回退。字号、字重见上方 Typography 表。长数字优先缩写并保留单位。
- **材质**　仅刘海从纯黑渐变到玻璃。其他三种形态用均匀的 `#050D19` 68% 底色，增加对比度时为 86%，降低透明度时为不透明的 `#17202A`。macOS 26 使用系统透明液态玻璃，旧系统用 HUD 毛玻璃。白色窗口上也必须看清次文字、日期和筛选项。
- **刘海**　收起宽度为摄像头遮挡区加 180，概览常规宽度至少 796 并按屏幕约束，高度为顶部区域加 310。首屏三卡，横滑吸附，无翻页控件。顶部加号悬停 0.32 秒显示「管理服务」。右下留给趋势预览。
- **边栏**　默认右侧，保留延伸到屏幕边缘的尾部。最小态仅一枚圆环，悬停只膨胀，点击才展开。展开后箭头在栏内底部，打开概览时竖栏仍可见。悬停图标看详情，单击回对应客户端，黑洞进入主窗。圆环低于或等于 10% 用金色，耗尽用红圈和感叹号，有时间才倒计时。未知值不能画成耗尽。
- **菜单栏与独立窗口**　菜单弹层纵向布局，底部导航，最多固定三项读数。主窗左侧导航，四块概览保留今日趋势、额度环、最近任务和用量分布。临时打开后关闭回原入口。各区尺寸、间距与圆角见上方布局表。
- **交互与图表**　刘海展开 0.32 秒、收起 0.22 秒、卡片吸附 0.19 秒。待机公转 9.6 秒一圈，运行兜底黑洞 3.6 秒一圈。完成和异常约 6 秒，权限和问答约 10 秒后保留待处理标记。年度热力图一列一周、每天一格、月份在下，悬停看本地日期与用量。榜单分数用点，区间用线，展示图的模型、机构、分数全部虚构。
- **验收**　在 Mac 图形会话执行 `bash verify.sh`。对照真实系统玻璃效果，核查明暗背景、降低透明度、增加对比度、减少动态效果、中英文、长文本、小屏幕和 0/1/3/4/12 个服务。复查边栏定位、临时主窗返回、热力图首末周、闰年和夏令时。
