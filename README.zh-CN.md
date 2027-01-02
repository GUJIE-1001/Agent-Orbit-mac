<p align="center"><a href="README.md">English</a> &nbsp;·&nbsp; <strong>简体中文</strong></p>

<h1 align="center">Agent Orbit · 星轨</h1>
<p align="center">
  面向多 Agent 用户的原生 macOS 常驻监测伴侣。<br>
  覆盖 19 款 AI 客户端的剩余额度、实时 <code>tok/s</code>、上下文余量、Token 历史与原地审批——抬眼即知，不打断工作流。<br>
  <sub>macOS 14 及以上 &nbsp;·&nbsp; Apple 芯片 &nbsp;·&nbsp; 纯 Swift / AppKit &nbsp;·&nbsp; 约 3.9 MB &nbsp;·&nbsp; MIT</sub>
</p>

<p align="center">
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.1.0/Agent-Orbit-macOS-arm64.dmg"><strong>下载 Mac 版 · v3.1.0</strong></a> &nbsp;·&nbsp;
  <a href="#安装与升级">快速安装</a> &nbsp;·&nbsp;
  <a href="#支持清单与边界说明">支持清单</a> &nbsp;·&nbsp;
  <a href="#仓库与源码结构">文件说明</a> &nbsp;·&nbsp;
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/tag/v3.1.0">版本说明</a>
</p>

![星轨 3.1 独立窗口液态玻璃 Bento 概览，展示今日 Token、额度圆环、浅色语义运行中任务卡、多段比例用量分布和 Mac 内存。模拟数据。](docs/images/v3.1/window-glass.jpg)

<p align="center"><sub>所有展示图均使用模拟数据，榜单中的模型、机构与分数均为虚构。应用原生支持简体中文与英文。</sub></p>

---

## 核心亮点

- **五种原生展示形态** — MacBook **刘海**（默认）、**边缘停靠**、**菜单栏**（仿 Dot 120Hz 两级平滑下拉）、**独立窗口**，以及全新可自由拖拽的 **悬浮球**。
- **四套全局高级主题** — 设置页一键全局切换 **液态玻璃（默认）**、**浅色**、**深色**、**暖色**（有机氛围渐变），浅/暖色模式自动将单色白 Logo 与黑洞标识切换为深墨色，全五形态统一生效。
- **19 家 AI 服务本地优先追踪** — 独立拆分 **Antigravity**（支持独立客户端、`Gemini.app` 内嵌 CodeMode 与本地 `language_server` Connect-RPC，无需单独安装 `agy`）、**ChatGPT / Codex**、**Gemini 与 Gemini CLI**、**Claude 与 Claude Code**（进程级 PID 存活追踪）、**DeepSeek**、**Grok**、**Kimi**、**MiniMax**、**千问 Qwen**、**智谱 GLM / ZCode**、**豆包 / 火山方舟**、**腾讯 TokenHub / CodeBuddy**、独立 **WorkBuddy**、**百度千帆**，并新增 **Hermes**、**OpenClaw**、**OpenCode**、**Cursor**、**GitHub Copilot** 本地只读适配与官方图标。
- **实时速度、上下文余量与已删会话留存** — 单次请求真实计时 `tok/s`、60 秒总消耗 `tok/min`、覆盖 16 家单次请求服务的 **上下文剩余百分比**；内置本机已删除会话归档，避免客户端定期清理旧日志导致历史数据蒸发。
- **原地权限审批与快捷回复** — 经核验的桌面辅助功能按钮与自愿接入的 `orbit-task --wait` CLI 钩子支持直接在刘海、边栏、菜单栏或独立窗口最小化浮窗中点击「允许 / 拒绝 / 回复」，绝不未经用户点击自动代批。
- **3D 光学玻璃琉璃天际线 & 周列聚焦热力图** — 去除全部廉价发光效果，提供简洁虚线网格折线、幽灵底槽柱状、低饱和且支持**年度悬停周列聚焦**的热力图，以及半透明多面体 **3D 光学玻璃 / 琉璃天际线**。
- **极致轻量与本地隐私** — 原生 Swift/AppKit 单包约 3.9 MB，无 Electron 常驻负担；只读本机日志，绝不复制登录凭据，无需录屏权限。

---

## 五种形态，按场景随心切换

### 1. MacBook 刘海（默认）
点击刘海展开首屏三张活跃服务卡，查看 5 小时/周额度、重置倒计时、右上角常驻 Mac 内存与 7 天趋势；实时 `tok/s` / `tok/min` 显示在底部独立胶囊内不遮挡内存。闲置悬停刘海即可看到正在运行的客户端图标环绕黑洞公转。

![刘海概览展示 ChatGPT、Gemini 与独立 Antigravity 的双周期额度、重置倒计时、Mac 内存和今日合计。模拟数据。](docs/images/v3.1/notch.jpg)

### 2. 悬浮球（3.1 全新形态）
可跨屏自由拖拽的 `.floating` 悬浮伴侣，不遮挡系统菜单与全屏视频。无任务且桌面 Agent 均最小化时自动收起为 58pt 动态闪烁黑洞球；桌面上打开任意 Agent（如正在 Antigravity 对话）或有任务运行时自动展开左侧自适应 **开放 C 形玻璃弧**（1–7 节点流畅缩放，带柔和无尾线环境光晕高亮）与右侧 **竖向遥测胶囊**（实时速率/额度 + Mac 内存）。点击核心黑洞球即可在旁展开统一主面板，悬浮球常驻不消失。

| 激活态悬浮球（液态玻璃） | 悬浮球（暖色主题） |
| :---: | :---: |
| ![液态玻璃悬浮球展开开放 C 形弧、Antigravity 光晕高亮、核心能量进度环与右侧竖向遥测胶囊。模拟数据。](docs/images/v3.1/orb-active.jpg) | ![暖色主题悬浮球，单色图标自动转深墨色并配植物绿能量环。模拟数据。](docs/images/v3.1/orb-warm.jpg) |

### 3. 菜单栏（仿 Dot 两级 120Hz 平滑滑动）
菜单栏图标随当前活跃服务实时切换，展开后变为向上收起箭头。单击从菜单栏边缘 120Hz 平滑滑出 **一级紧凑小卡**（当前服务、实时速率、今日总量与 Mac 内存）；双指向下滑即可跟手拉伸并展开为 **二级底部最新主面板**，上滑逐级折回小卡与菜单栏。

| 一级紧凑小卡 | 二级底部最新主面板 |
| :---: | :---: |
| ![菜单栏一级小卡显示实时速率、活跃服务额度环、今日总量与 Mac 内存。模拟数据。](docs/images/v3.1/menu-compact.jpg) | ![菜单栏二级主面板将最新活跃服务锚定底部，上方展示今日总量与 7 天趋势。模拟数据。](docs/images/v3.1/menu-full.jpg) |

### 4. 边缘停靠
贴合屏幕左/右侧边缘，采用精确路径 `NSVisualEffectView` 遮罩实现无缝大弧度 S 形曲线。桌面打开 Agent 时保持活跃；完全闲置缩为贴边小凸边，鼠标移入展开透明黑洞星轨彩蛋。点击展开的竖栏内置 Mac 内存与设置入口，打开概览或设置时边栏均常驻在旁不隐藏。

| 边缘停靠详情面板 | 闲置黑洞悬停彩蛋 |
| :---: | :---: |
| ![边缘停靠详情面板展示 ChatGPT 额度环、今月 Token 与浅色语义运行中任务卡。模拟数据。](docs/images/v3.1/edge-dock.jpg) | ![边缘闲置悬停时展开微型黑洞星轨彩蛋。模拟数据。](docs/images/v3.1/edge-peek.jpg) |

### 5. 独立窗口
统一 14pt Bento 网格对齐的主工作台：左侧导航带强调竖条、顶栏右侧配备 Mac 内存/实时速率胶囊、概览整合今日趋势、额度环、浅色语义运行中任务卡以及多段比例用量分布条。从任意紧凑形态点击黑洞均可临时打开独立窗（**⌘W** 返回原形态），后台刷新与全屏切换绝不抢占聚焦。

---

## 四套全局主题

在 **设置 → 界面风格** 中一键切换，五种形态同步生效。实色主题自动关闭窗口后玻璃模糊以节省性能，浅色与暖色自动将单色白图标转为深墨色。

| 暖色（有机氛围） | 浅色（清爽建筑风） | 深色（哑光石墨） |
| :---: | :---: | :---: |
| ![暖色主题独立窗口，柔桃粉至薄荷绿氛围底搭配纯白卡片与植物绿强调。模拟数据。](docs/images/v3.1/window-warm.jpg) | ![浅色主题独立窗口，冷灰底搭配纯白卡片与钴蓝强调。模拟数据。](docs/images/v3.1/window-light.jpg) | ![深色主题独立窗口，哑光石墨底搭配珊瑚橙与翠绿强调。模拟数据。](docs/images/v3.1/window-dark.jpg) |

---

## 交互式图表与模型排行榜

在任意形态进入 **Token** 页，支持按服务与时段（`今天` / `近 7 天` / `近 1 个月` / `近 1 年` / `全部`）筛选，并提供四类零廉价发光的精致图表：

- **3D 光学玻璃 / 琉璃天际线** — 半透明切面光学玻璃棱柱，置于细刻等距坐标网底板之上，带塔底折射光斑、棱柱内光学芯柱、斜向玻璃反光带与双层切面水晶顶盖；随主题呈现 *冰蓝琉璃*（液态玻璃）、*澄蓝水晶*（浅色）、*琥珀烟晶琉璃*（深色）与 *青玉琉璃*（暖色），悬停塔顶即刻高亮菱形顶盖并显示日期与 Token 读数。
- **年度周列聚焦热力图** — 低饱和克制的日历热力图，每列一周；鼠标移到任意周列时，该周列保持 100% 清晰凸显，其余周列自动降透至 24% 形成聚焦视野。
- **趋势折线 & 幽灵底槽柱状图** — 虚线参考网格、干净平滑曲线与浅底槽圆角柱。

| 3D 光学琉璃天际线（液态玻璃） | 青玉琉璃天际线（暖色主题） |
| :---: | :---: |
| ![液态玻璃主题下的年度 3D 冰蓝光学琉璃天际线。模拟数据。](docs/images/v3.1/skyline-glass.jpg) | ![暖色主题下的年度 3D 青玉琉璃天际线。模拟数据。](docs/images/v3.1/skyline-warm.jpg) |

| 年度热力图 · 悬停周列聚焦 | 模型排行榜（Epoch ECI & Arena） |
| :---: | :---: |
| ![年度热力图悬停聚焦效果：当前周列高亮清晰，其余列自动降透并浮出当日读数。模拟数据。](docs/images/v3.1/heatmap-focus.jpg) | ![模型排行榜界面，包含统一分段式筛选栏与分类栏。模拟虚构数据。](docs/images/v3.1/rankings.jpg) |

---

## 原地审批、CLI 钩子与最小化提醒

当受支持的 Agent 发起权限确认或等待回答时，星轨会在刘海、边栏、菜单栏直接弹出交互横幅；当独立窗口最小化或隐藏时，会在屏幕右上角弹出**非激活态悬浮提醒胶囊**（鼠标悬停暂停自动消失）并附带 Dock 角标提示：

![刘海内直接弹出允许与拒绝按钮，用户点击即可原地确认权限。模拟数据。](docs/images/v3.1/inline-action.jpg)

- **桌面端经核验的原地允许/拒绝**：通过 macOS 辅助功能（无需录屏）校验成对审批按钮后提供一键「允许 / 拒绝」；未识别的弹窗直接跳回原客户端处理。
- **自愿接入的 CLI 交互钩子（`orbit-task --wait`）**：命令行工具可通过本机端口弹出审批或选择题回复并阻塞等待用户选择：
  ```bash
  # 发起交互式权限审批（标准输出返回 allow/deny JSON）
  "/Applications/Agent Orbit.app/Contents/MacOS/orbit-task" \
    --wait --kind permission --service claude --title "执行数据库迁移脚本"

  # 发起快捷选项或自定义文本回复
  "/Applications/Agent Orbit.app/Contents/MacOS/orbit-task" \
    --wait --kind question --service codex --title "请选择发布环境" --options "测试环境,生产环境"
  ```
- **安全红线**：星轨**绝不**在未经用户明确点击的情况下自动批准任何权限或代填回答。

---

## 支持清单与边界说明

星轨仅展示本机检测到的、用户手动连接的或已有历史记录的服务。运行期间新下载并启动的桌面或 Electron 客户端会在激活/启动时自动注册并开始监听，无需重启星轨。

> **图例**：**实测** = 已在真机 Mac 上以真实流量核对 · **✓** = 已实现并通过自动化夹具验证 · **换算** = 按官方周额度变化比例分摊 · **条件** = 需特定事件、控件或授权 · **—** = 来源未提供（绝不虚构）。

<details open>
<summary><strong>19 家服务详细支持矩阵（本地路径、额度、历史、实时速率、上下文与原地操作）</strong></summary>

| 服务 / 客户端 | 本机数据路径 / 来源 | 剩余额度与重置 | 历史 Token 与已删留存 | 实时 `tok/s` 与上下文余量 | 任务提醒与原地操作 |
| --- | --- | :---: | :---: | :---: | :---: |
| **ChatGPT / Codex** | `~/.codex/`、`codex app-server`（多路径发现 + 纯 CLI rollout 兜底） | **实测** 5 小时与周额度（`resetsAt + 30s` 边界刷新） | **实测** 本机 + 归档留存 + 账号日汇总 | **实测** 单次计时 `tok/s` · 上下文 ✓ | 轮次状态 · 桌面 AX **允许/拒绝** · 提问检测 |
| **Antigravity** | `~/.gemini/antigravity/brain`、`~/.gemini/antigravity-ide/brain`、本地 `language_server` Connect-RPC 或 `agy` | ✓ 独立额度池（本地 RPC 兜底，免单独装 `agy`） | ✓ Gemini/Claude/GPT 步骤 + 归档留存 | ✓ `created_at`→落盘耗时 `tok/s` · 上下文 ✓ | 状态/步骤 · 工具提问 · `Gemini.app` 内嵌 CodeMode 双层识别 |
| **Gemini 与 Gemini CLI** | `Gemini.app` 辅助功能 / 可选 Chrome 扩展、`~/.gemini/tmp/` | **实测** 5 小时与周额度 | **实测** CLI 消息 + 普通聊天换算 | ✓ CLI 输出 · 上下文 ✓ | 桌面日志 · CLI 实时任务 · 桌面 AX **允许/拒绝** |
| **Claude 与 Claude Code** | `~/.claude/projects/`、`~/.claude/sessions/<pid>.json`、Claude 桌面端 | ✓ 桌面额度与会员识别 | ✓ 历史回复 + 缓存 + 归档留存 | ✓ 回复分项 · 上下文 ✓ | PID 存活追踪与僵死回收 · 桌面 AX **允许/拒绝** · `AskUserQuestion` |
| **DeepSeek（Harness & API）** | Harness Zstd/JSONL 日志、API Key（仅余额）、账单导入、可选本地转发 | ✓ API 余额 / 条件桌面 | **实测** 本机 + 旧版历史 + 账单导入 | **实测** Harness / 转发 `tok/s` · 上下文 ✓ | 主会话 / 转发 · 交互与问答事件 |
| **Kimi（Code & Work）** | Kimi Code 本地 wire 日志、Kimi Work 桌面端、订阅 Key / Moonshot API | ✓ 5h–月周期窗口 + 余额 | **实测** Kimi Work + 本机会话 | ✓ Wire 事件 · 上下文 ✓ | **实测** 完成提醒 · 审批与提问事件 |
| **Grok Build** | 本机 Grok CLI / 推理日志、Grok Build CLI | ✓ CLI 或账单周期 | ✓ 本机轮次与会话 | ✓ 本机轮次 · 上下文 ✓ | 轮次状态 · 条件审批/提问 |
| **MiniMax（Code / M Plan）** | 本机 v2 SQLite 数据库与日志、区域 Key 或 `mmx` | ✓ 套餐窗口 + 钱包余额 | ✓ 本机数据库与快照 | ✓ 带时间戳 v2 · 上下文 ✓ | v2 轮次 · 同步问答记录 |
| **智谱 GLM / ZCode** | 本机 ZCode 日志/库、国内 BigModel / 国际 Z.ai Key | ✓ 套餐窗口 + 余额 + MCP 池 | ✓ 本机日志 + 今昨两天模型合计 | ✓ 计时数据库轮次 · 上下文 ✓ | 轮次状态 · 条件审批/提问 |
| **千问 Qwen Code / 百炼** | `~/.qwen/` 本机日志、`bl` CLI | ✓ 通过 `bl` 查个人套餐 | ✓ 助手消息去重 | ✓ 助手输出 · 上下文 ✓ | 轮次/检查点 · 明确等待审批状态 |
| **豆包 / 火山方舟** | `arkcli`、可选已授权订阅页 | ✓ 订阅页或 `arkcli` | ✓ 仅 Agent Plan 近 7 天小时汇总 | — | 条件（`orbit-task` 或网页） |
| **腾讯 TokenHub / CodeBuddy** | 本机 CodeBuddy 会话、`tccli` | ✓ 个人 TokenHub 套餐 | ✓ 本机会话 | ✓ 带时间戳输出 · 上下文 ✓ | 本机轮次 · 桌面 AX |
| **WorkBuddy（独立服务）** | `~/.workbuddy` 本机会话、个人访问令牌 | ✓ WorkBuddy 积分 | ✓ 本机会话 | ✓ 带时间戳输出 · 上下文 ✓ | 本机轮次 · 桌面 AX |
| **百度千帆** | 可选 Chrome 扩展连接控制台用量页 | ✓ 订阅页可见额度与周期 | — | — | 条件（网页） |
| **Hermes Agent** | `~/.hermes/state.db`（只读 SQLite） | — | ✓ 多模型会话 + 归档留存 | ✓ 计时输出 · 仅显式上下文列 | 本机轮次活动 / `orbit-task` |
| **OpenClaw** | `~/.openclaw` 会话 JSONL 日志 | — | ✓ 本机会话 + 归档留存 | ✓ 实时输出 · 上下文 ✓ | 实时任务与轮次活动 |
| **OpenCode** | OpenCode 本机 SQLite 数据库与旧版消息日志 | — | ✓ 本机会话 + 归档留存 | ✓ 计时输出 · 上下文 ✓ | 实时轮次活动 |
| **Cursor** | 本机 Cursor Agent 会话记录（只读，不读登录凭据） | — | ✓ 本机会话 + 归档留存 | ✓ 输出增量 · 上下文 ✓ | 实时轮次活动 |
| **GitHub Copilot** | `~/.copilot/session-state`（只读本机日志） | — | ✓ 本机用量与缓存 + 归档留存 | ✓ 输出增量 · 上下文 ✓ | 实时轮次活动 |

</details>

### 明确不支持与设计红线

| 类别 | 当前边界与原因 |
| --- | --- |
| **Windows / Linux / Intel Mac** | 暂不支持。当前为面向 Apple 芯片与 macOS 14+ 的纯原生 Swift/AppKit 应用。 |
| **跨设备云端同步 / 远程 SSH 采集端** | 不包含。星轨专注单机本机优先，不搭建云端聚合服务。 |
| **复制浏览器凭据或偷偷开隐藏标签页** | 严禁实现。绝不窃取浏览器 Cookie/Token，也不在后台拉起隐藏标签页抓账单。 |
| **未经点击自动同意审批** | 严禁实现。所有「允许 / 拒绝 / 回复」必须由用户主动点击触发。 |
| **虚构额度、缺值填零或用余额反推历史 Token** | 严禁实现。无读数显示 `—`；预付余额不反推历史用量；未知模型上下文上限保持隐藏不瞎猜。 |
| **DeepSeek 开放平台网页登录与关页自动同步** | 已在 v3.0（Build 25）移除。已保存的历史旧日汇总继续只读保留并参与合并。 |
| **Apple 官方公证** | 发行包使用本地临时签名（ad hoc）。打开前请核对 `SHA256SUMS.txt` 校验和。 |

逐家实测记录与统计口径详见 [docs/zh-CN/AgentCapabilities.md](docs/zh-CN/AgentCapabilities.md) 与 [docs/zh-CN/LocalUsage.md](docs/zh-CN/LocalUsage.md)。

---

## 安装与升级

1. 先退出旧版 Agent Island 或 Agent Orbit（**设置 → 退出插件**）。
2. 下载 [**Agent-Orbit-macOS-arm64.dmg**](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.1.0/Agent-Orbit-macOS-arm64.dmg)，打开后将 **Agent Orbit** 拖入右侧 **应用程序（Applications）** 覆盖安装（自动保留历史记录、钥匙串密钥与偏好设置）。
3. 推出安装盘，从「应用程序」启动 **Agent Orbit**。
4. 点击面板顶部 **＋** 管理服务。如需识别桌面端对话与原地审批按钮，请前往 **系统设置 → 隐私与安全性 → 辅助功能** 允许 **Agent Orbit**。

> [!IMPORTANT]
> 发行包使用本地临时签名，未经 Apple 公证。打开前请先核对 [SHA-256 校验清单](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.1.0/SHA256SUMS.txt)。若 macOS 提示无法验证开发者，请参考 [Apple 官方指南](https://support.apple.com/zh-cn/102445)。升级临时签名版本后若辅助功能失效，在列表中先用「−」移除旧条目，再用「＋」重新添加 `/Applications/Agent Orbit.app` 即可。

**可选 Chrome 同步组件（1.4.4）**：如需后台刷新 Gemini 额度或读取受支持的订阅网页，下载 [Agent-Orbit-Gemini-macOS-arm64.zip](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.1.0/Agent-Orbit-Gemini-macOS-arm64.zip) 并查看 [图文指南](docs/zh-CN/Gemini.md)。本机会话统计不依赖 Chrome 扩展。

<details>
<summary>校验安装包、自行构建或卸载</summary>

```bash
# 校验 DMG 哈希
grep '  Agent-Orbit-macOS-arm64.dmg$' SHA256SUMS.txt | shasum -a 256 -c -

# 从源码测试与构建（需 Apple 芯片 Mac 与 Xcode Command Line Tools）
bash test.sh
bash verify.sh
bash build.sh
```

卸载时先在设置退出星轨，将 `/Applications/Agent Orbit.app` 移到废纸篓，并在辅助功能中移除授权。如安装过 Chrome 同步组件，按 [移除说明](docs/zh-CN/Gemini.md#移除扩展与本机组件) 清理。

</details>

---

## 仓库与源码结构

完整英文文件与模块职责索引见 [README.md#repository--file-guide](README.md#repository--file-guide) 与 [docs/Development.md](docs/Development.md)；中文构建与测试说明见 [docs/zh-CN/Development.md](docs/zh-CN/Development.md)。

---

## 许可与致谢

- 采用 [MIT 许可证](LICENSE) 开源。
- 服务官方图标来源于 LobeHub，随附许可见 [Assets/Lobe-LICENSE.txt](Assets/Lobe-LICENSE.txt)。
- 压缩日志解压使用内置 Zstandard（[Vendor/zstd/LICENSE](Vendor/zstd/LICENSE)）。
- 本地优先遥测与多工具统计思路部分参考 [Javis603/token-monitor](https://github.com/Javis603/token-monitor)。
- Agent Orbit 为独立开源项目，与 OpenAI、Google、Anthropic 及所列各家服务商无隶属关系。
