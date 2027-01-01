<p align="center">
  <img src="docs/images/orbit.jpg" width="100%" alt="Agent Orbit 星轨，刘海待机光环和 ChatGPT、Gemini、Claude 用量概览。图中为演示数据。">
</p>

<h1 align="center">Agent Orbit · 星轨</h1>
<p align="center">
  <strong>还有多少额度？哪个任务结束了？抬眼看一眼刘海。</strong><br>
  <sub>macOS 14+　 ·　 Apple 芯片　 ·　 简体中文 / English　 ·　 MIT</sub>
</p>

<p align="center">
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/Agent-Orbit-macOS-arm64.dmg"><strong>↓ 下载 Mac 版 3.0.0</strong></a>　 ·　
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/Agent-Orbit-Gemini-macOS-arm64.zip">Chrome 组件 1.4.4</a>　 ·　
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/tag/v3.0.0">版本说明</a>　 ·　
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/SHA256SUMS.txt">SHA-256</a>
</p>

## 3.0.0 正式版

星轨支持 12 家服务。在概览顶部的 **＋** 上悬停会看到「管理服务」。单击可连接服务，也可从设置进入。概览和 Token 列表只显示本机检测到的客户端或已有连接和用量的服务。支持的完整名单在管理页。

在 **设置 → 显示方式** 中切换，选择会自动保存。刘海保留黑色渐变。其余三种面板在 macOS 26 上用透明液态玻璃，macOS 14、15 使用系统毛玻璃，也会遵循「降低透明度」设置。

| 方式 | 操作 |
| --- | --- |
| 刘海 | 默认入口。悬停待机黑洞，查看仍在运行的服务。单击打开概览 |
| 边缘停靠 | 默认靠右。拖动调整位置，悬停放大，单击展开。悬停图标看详情，单击图标回到对应客户端。底部箭头切换旁边的概览，竖栏保持可见。点今日用量收起 |
| 菜单栏 | 点黑洞图标展开今日趋势和服务列表，右键打开设置。支持自动、仅图标，或按点击顺序挑选最多三项指标。再次点选可取消 |
| 独立窗口 | 点刘海、菜单栏或边栏里的黑洞临时打开主窗。点红色关闭按钮或按 ⌘W 回到原形态。只有在设置里选「独立窗口」才会保留 Dock 入口，关窗后可从 Dock 打开。任务提醒单独显示 |

小图标优先显示等待处理或正在运行的服务。圆环依次看五小时、每周或其他可读额度。用尽时显示红圈和感叹号，已知重置时间时再显示倒计时。只有余额时显示金额，缺少读数时显示横线或「暂无额度数据」。历史用量在 Token 页查看。边栏详情的本月从本机自然月第一天开始计算，趋势页「近 1 个月」是滚动区间。

**速度与任务**　待处理的授权和问答优先。正常运行时，刘海右侧依次显示近期输出、近一分钟消耗、重置倒计时。都不可用时显示旋转黑洞。边栏、菜单栏和窗口也按可读数据显示速度。点击任务行查看输入、输出、缓存与子任务，点击服务图标返回客户端。上下文剩余与账号额度分别显示。

**用量图表**　独立窗口的 Token 页可以切换折线、柱状、热力和天际线。选「近 1 年」和「热力」，每列是一周，悬停查看某天的 Token 数。

**[模型排行榜](docs/Rankings.md)**　综合默认看 Epoch AI 的跨基准指数，编程默认看 Arena 的编程任务表现，两者都能切换到回答偏好榜。

**消费金额**　服务卡片的今日金额优先取当日消费数据，部分服务按同账号同币种的日内余额下降估算。首次读取余额之前的消费可能缺失，充值、抵扣和赠金可能影响估算。详见[套餐与余额](docs/Plans.md)。

**[各 Agent 能力、实测范围和限制](docs/AgentCapabilities.md)** · [十二家服务的来源与参考代码](docs/ProviderComparison.md)

**近期输出** 采用最近 10 秒新增的输出 Token 除以 10，单位为 tok/s。只在结算时给出输出量的客户端会延迟显示。仅有总量增量时，tok/min 显示过去 60 秒的总消耗，含输入与输出。两者都没有时隐藏速度。日志里的任务均速按总 Token 除以实际用时，包含输入、工具和等待时间。缓存覆盖不全时标注「部分」。

概览先排有任务进行的服务，再排仍运行的客户端，退出且没有活动任务的服务排在后面。同一组按最近使用时间排序。刘海先显示前三项。鼠标在卡片上左右拖动、滚动滚轮，或用触控板双指滑动即可切换。点「概览」回到最近使用的服务。底部保留今日合计和七天用量预览，查看其他卡片时合计范围保持不变。

- **[DeepSeek API](docs/DeepSeek.md)**　Harness 历史会自动出现在 DeepSeek 一栏。旧版已同步的开放平台用量合并保留。3.0.0 不提供开放平台网页登录和关页同步，Chrome 组件 1.4.4 同时移除该站点权限。Key 可查余额，账单支持 ZIP 或 CSV。也可以导入逐次响应、查看 Claude Code 中标明 DeepSeek 的请求，或手动开启本机转发来记录后续用量。支持输入、输出、缓存命中与未命中明细。
- **[Grok、Kimi、MiniMax、智谱、千问、豆包、腾讯和百度](docs/Plans.md)**　按服务选择套餐、[本机记录](docs/LocalUsage.md)或订阅网页。网页模式需要[新版 Chrome 组件](docs/Gemini.md)。订阅页只提取明确显示的额度与恢复时间。不同客户端能提供的字段各异，缺失时显示横线。
- **缓存命中率**　按所选时段内有计数的输入 Token 加权。包括能提供缓存计数的 Codex、Claude Code、Gemini CLI 和 Antigravity 本机记录。会员百分比换算出的用量不参与命中率计算。
- **[任务提醒与日志](docs/Tasks.md)**　Kimi Work、Kimi Code、Qwen Code、MiniMax Code、Grok Build、智谱 ZCode 和 DeepSeek Harness 已接入本机任务。完成、异常、权限与问答按可用信号提醒，单次 Token 无法确认时显示横线。普通桌面聊天需要可识别的控件，网页任务需单独授权。DeepSeek 转发支持可选逐请求提醒和多次调用归组。

## 快速安装

1. **下载并打开** [Agent Orbit.dmg](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/Agent-Orbit-macOS-arm64.dmg)。升级前先在齿轮菜单退出旧版 Agent Island 或 Agent Orbit。
2. **拖到右侧的「应用程序」**。拷贝完成后推出安装盘，从「应用程序」打开 Agent Orbit。升级会沿用原有用量记录和语言设置。
3. **把鼠标移到刘海，单击星轨**。没有可见的客户端、也没有任务时，星轨只在悬停时出现。刘海模式不占用 Dock。没有实体刘海时，重新打开 Agent Orbit 即可调出面板。

<p align="center"><img src="docs/images/install.jpg" width="780" alt="安装盘实拍。将左侧黑洞图标拖到右侧 Applications 文件夹。"></p>

> [!IMPORTANT]
> 发行包使用本地临时签名，未经 Apple 公证。若 macOS 提示无法验证开发者，先核对下载来源和 [SHA-256](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/SHA256SUMS.txt)。确定信任后，可按 [Apple 指南](https://support.apple.com/zh-cn/102445) 在「系统设置 → 隐私与安全性」中选择「仍要打开」。若提示文件损坏或检测到恶意软件，请停止安装。

### 按需开启

- **识别桌面聊天和权限请求**　到「系统设置 → 隐私与安全性 → 辅助功能」允许 Agent Orbit。需要同步 Gemini 时，打开桌面版「设置 → 用量限额」。
- **在后台刷新 Gemini**　下载 [Gemini 同步组件 1.4.4](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/Agent-Orbit-Gemini-macOS-arm64.zip)，解压后双击安装器。首次安装还需在 Chrome 里加载一次。已有扩展只需更新后点「重新加载」。[查看图文步骤 →](docs/Gemini.md)

<details>
<summary><strong>校验下载或自行构建</strong></summary>

将安装包和校验清单放在同一目录，在该目录运行以下命令。只下载主应用时，检查 DMG 对应的这一行即可。

```bash
grep '  Agent-Orbit-macOS-arm64.dmg$' SHA256SUMS.txt | shasum -a 256 -c -
```

下载两个安装包后，可以直接运行 `shasum -a 256 -c SHA256SUMS.txt`。自行构建需要 Apple 命令行工具，在仓库根目录执行 `bash build.sh`，解压 `build/Agent-Orbit.zip` 即可。详见[构建与测试](docs/Development.md)。

</details>

## 主要功能

- **待机时**，没有可见客户端和运行任务时，刘海两侧隐藏。将指针移到实体刘海上，Agent 图标会沿着黑洞光环旋转。单击展开概览，移开即停止旋转。
- **收起时**，黑色面板贴合刘海。左侧显示当前客户端和剩余额度，右侧显示重置倒计时。其他客户端还有任务时，它的图标会叠在当前图标左下方。
- **概览**同时显示最多三个客户端的会员标识、剩余额度、更新时间和今日 Token 用量。Gemini 一栏可切换成 Antigravity。两个服务使用同一个 Google 账号时共用会员标识，各自显示额度和重置时间。下方显示今日合计与近七天趋势。
- **任务**把进行中和最近结束的任务并排显示，两栏可以独立滚动。原有客户端与新增服务各保留最近 32 条，合并按时间排序。结束时显示用时和单个任务的用量，1M 表示一百万个 Token。主动取消不会触发完成提醒。
- **Token** 支持今天、近七天、近一个月、近一年和全部历史。每个服务只显示一个合计，切换额度来源仍保留可读的本机用量。当前时段为空时可点「历史」查看全部记录。可按客户端筛选，并将指针移到曲线上查看具体时段的数值。
- **低额度提醒**在额度降至 10% 或以下时自动出现，耗尽时再次提示。点击提醒可收起。

### 切去做别的事，也能知道任务在等你

<p align="center">
  <img src="docs/images/permission.png" width="48%" alt="ChatGPT 需要确认权限的刘海横幅">
  <img src="docs/images/question.png" width="48%" alt="Codex 等待回答的刘海横幅">
</p>

ChatGPT、Gemini 或 Claude 在后台弹出权限请求时，点刘海横幅回到发出请求的窗口。ChatGPT / Codex 让你回对话选答案时，会单独显示「需要你回答」。横幅 10 秒后收起，未查看的请求在刘海右侧保留金色图标。插件不会替你批准操作或提交回答。图中为模拟任务。

权限提醒依赖 macOS 辅助功能和桌面客户端提供的按钮。Gemini 定位到原窗口，ChatGPT / Codex 和 Claude 在能确定会话时还可通过应用链接返回。已切走且客户端没有提供控件的对话、浏览器标签页和独立终端里的权限提示可能无法识别。Codex 选择题从本机进行中的任务记录识别。

## 使用方法

| 操作 | 效果 |
| --- | --- |
| 待机时悬停实体刘海 | 显示光环，移出后收起，单击打开概览 |
| 点提醒横幅或右侧金色图标 | 打开等待确认或回答的任务 |
| 点刘海其他位置 | 展开玻璃面板。点右上角向上箭头或面板外部收起 |
| 点客户端图标、名称、额度或任务行 | 打开对应的本机客户端。点客户端旁的刷新箭头可单独更新额度 |
| 点「今日 Token」或底部合计 | 查看单个客户端今天的图表，或查看全部客户端的用量趋势 |
| 点 Gemini 旁的双向箭头 | 切换到 Antigravity 后，「今日 Token」只显示它当日的用量。刷新按钮只更新当前一侧 |
| 在「Token」页选择 Gemini | 查看普通聊天、Antigravity 和 Gemini CLI 的合并曲线。套餐随账号识别 |
| 点顶部内存读数 | 切换整台 Mac 的内存概况与明细。每三秒采样一次，收起即停止 |
| 点齿轮或右键点刘海 | 切换简体中文和 English，或退出插件 |

只有独立窗口模式会在 Dock 显示应用图标。待机光环和边缘栏按正在运行的客户端和活动任务显示图标。ChatGPT 和 Codex 共用一个图标。全部退出后只保留黑洞。开启系统「减弱动态效果」时，图标静止。没有实体刘海的显示器继续使用原有隐藏方式，重新打开 Agent Orbit.app 即可调出工作台。

## 客户端支持

| 客户端 | 额度与任务 | Token 数据来源 |
| --- | --- | --- |
| ChatGPT / Codex | 读取 Codex 额度与任务记录。普通聊天只能识别部分状态 | 历史优先读取 Codex 个人资料。今天与单个任务使用本机会话和归档 |
| Gemini | 读取桌面用量页或通过可选组件同步，使用本机事件识别任务 | 普通聊天按周额度换算，Antigravity 和 Gemini CLI 使用本机日志中的 Token 数 |
| Claude | 自动读取桌面端有效额度，通过辅助功能识别普通聊天 | 普通聊天按周额度变化换算，Claude Code 读取项目日志中的输入、输出与缓存用量 |

**会员与额度**　ChatGPT Pro 在概览隐藏 5 小时额度，刘海只显示百分比和倒计时。Plus 等其他套餐按实际返回的有效窗口显示。Claude 可从本机用量数据或已打开的桌面端侧栏识别 Free、Pro、Max 和 Ultra 等会员，读取侧栏需要辅助功能权限。Antigravity 无法确认会员时隐藏标识。额度缺失时不会填入 0%。

**核对 Codex 累计用量**　进入「Token」，选择 ChatGPT 和「全部」。看到「Codex 账户」时，累计值取自个人资料，近七天、近一个月、近一年按账户日记录汇总。最近记录日期可能早于今天。「今天」按 Mac 本地时间统计，单个任务按任务编号匹配，两者都不会再加到账户累计。账户数据不可用时，标题会标明「本机记录」，可读范围取决于保留的会话。切换账号后可在概览点 ChatGPT 旁的刷新箭头，再进入历史页。

**核对 Claude 用量**　任务列表分开显示 Claude 回复和 Claude Code 任务，概览和 Token 图表合并两者。普通聊天需要桌面端写入有效周额度，并允许辅助功能识别回复。首次采样作为起点，不把本周此前的消耗计入今天。后续只换算与本机识别到的回复对应的周用量增量。

| Claude 会员 | 每周参考值 | 每消耗 1 个百分点 |
| --- | ---: | ---: |
| Pro | 8.18 亿 | 8.18M |
| Max | 40.9 亿 | 40.90M |
| Ultra | 80.8 亿 | 80.80M |

这些参考值由项目设定，不能当作 Anthropic 公布的 Token 上限。两个 Max 倍率共用 Max 基准。Free、Team、Enterprise 和未确认的套餐只统计可读取的 Claude Code 记录。

[Claude 普通聊天与 Code 共用限额](https://support.claude.com/en/articles/11647753-how-do-usage-and-length-limits-work)。同一段时间内两者都有活动时，从换算量中扣除这段时间已记录的 Code 数量，剩余部分在普通回复间均分。Code 任务始终保留日志原值。采样延迟、舍入、跨设备使用、同时运行多项任务或日志缺失都会影响普通聊天的精度。任务没有可归属的增量时显示横线。

**核对 Gemini 用量**　Gemini 栏、底部合计和 Token 图表都包含普通聊天、Antigravity 和 Gemini CLI 的用量。切换到 Antigravity 后，该栏只显示本机当天记录的 Antigravity 用量，底部合计与图表保持不变。任务列表分别显示 Gemini 普通聊天和 Antigravity 的用量。Antigravity 按用户输入归组，累加 Gemini 模型的输入、缓存读取和输出。同一模型步骤只计一次。Gemini 应用与 Antigravity 有各自的[基础额度](https://support.google.com/googleone/answer/14534406?hl=en)，可在概览分开查看。Antigravity 需要已登录的 [agy 命令行工具](https://antigravity.google/docs/cli/commands/usage/)，其登录状态与浏览器相互独立。要匹配会员，请安装或更新到 [Gemini 扩展 1.4.4](docs/Gemini.md#从旧版扩展更新)。

**普通聊天的换算方式**　周额度已用百分比乘以每周参考值。Pro 为 2.58 亿、Ultra 5× 为 12.91 亿、Ultra 20× 为 51.64 亿 Token。只在确认对应档位后换算，5 小时额度不参与。已记录的用量保留当时的基准。

如果显示「Ultra ↗」，点标识可在 Chrome 打开 Google One 核对[当前方案](docs/Gemini.md#核对-ultra-档位)。无法确认倍率时仍显示 Ultra，并保留已记录用量和日志提供的 Token。

[Google 按算力限制用量](https://support.google.com/gemini/answer/16275805?hl=zh-Hans)。以上数值是应用采用的参考基准，当前数据源没有普通聊天逐条 Token 计数。首次读取时按本周可匹配的聊天均分已用量，之后按每次新增的百分点分摊。同一百分比下有新回复时，最近一笔会重新分配，周合计保持不变。任务归属到开始时间，缺少任务时间时按读数时间计入。换算结果可能偏离实际消耗。

**横线表示暂时没有可用数据。** 普通聊天尚未读到有效消耗，或其他客户端无法匹配任务编号时，单条任务会显示横线。

## 隐私与资源占用

原有三个客户端的任务识别和用量汇总在本机完成，无需录屏或填写 API 密钥。应用读取本地任务标题和会话用量，在用户缓存目录中保存文件标识、进度、按小时汇总的计数和任务编号。Gemini 和 Claude 普通聊天的周额度变化和任务时间保存在本机偏好设置中。为区分 Claude 的组织，应用还保存一段组织标识摘要。读取压缩归档时会短暂调用 ChatGPT 自带的 Node 进程。刷新 ChatGPT 额度或打开多日用量页时，应用可能通过已登录的 ChatGPT 客户端发起只读查询。账户累计和日记录仅在内存中临时保留。可选的 Gemini 扩展使用 Chrome 现有的登录状态查询 Google。核对 Antigravity 与 Gemini 是否使用同一账号时，插件仅在本机内存中比对临时摘要，不保存邮箱。核对 Ultra 时只识别 Google One 当前方案的标题。

星轨自动读取已识别客户端的本机会话用量和任务状态。可以在服务设置中停用。官方接口、额度查询命令和订阅网页按用户选择访问。手动添加的密钥保存在本机钥匙串。DeepSeek 用量数据库保存计数、时间和去重标识，不保存账单原文或对话正文。转发默认关闭，开启后客户端的请求、密钥和回复会经过星轨的内存。详见[查询方式与隐私](docs/Plans.md#查询方式与隐私)和[转发与停用说明](docs/DeepSeek.md)。

新增服务的任务日志仅保存来源、状态、时间、编号摘要和计数。启用服务后可通过本机接口接收[任务状态](docs/Tasks.md)。

识别权限时，应用在本机读取目标窗口、会话标题和相关控件。选择题只在内存中跟踪请求编号，不保存问题正文或答案。

面板展开时使用系统玻璃材质和 Core Animation。任务列表只绘制可见行及相邻缓冲行，更新内存读数和概览用量时只重画对应区域。收起后释放大图层和滚动视图。macOS 可能保留字体、绘图缓存和空闲内存页。测量方法见 [构建与测试](docs/Development.md)。

<details>
<summary><strong>常见问题与卸载</strong></summary>

**更新后，辅助功能开着却无法识别聊天怎么办？**

本版发行包和本地构建使用临时签名。更新后，macOS 可能仍保留旧授权。在辅助功能列表中用「−」移除原条目，再用「＋」添加当前安装位置的 Agent Orbit.app 并开启。

**为什么 Gemini 的数字没有跟着更新？**

在概览中点 Gemini 旁的刷新图标。确认 Chrome 正在运行，扩展所在的浏览器个人资料与桌面客户端使用同一 Google 账号。没有 Gemini 任务时不会定时查询，可以手动刷新。详见[同步与排查](docs/Gemini.md#连接排查)。

**如何卸载？**

在设置里退出应用，再将 Agent Orbit.app 移到废纸篓。可在系统设置中移除辅助功能授权。若安装过扩展，按[移除扩展与本机组件](docs/Gemini.md#移除扩展与本机组件)清理对应文件。

</details>

## 开发与许可

[构建与测试](docs/Development.md) · [Swift 源码](Sources/) · [Chrome 扩展与本机通信](Browser/) · [1.3 界面存档](docs/images/)

项目采用 [MIT 许可证](LICENSE)。客户端图标来自 LobeHub，随附[原始许可](Assets/Lobe-LICENSE.txt)。压缩任务日志使用 [Zstandard 解码器](Vendor/zstd/LICENSE)。Agent Orbit 是独立项目，与 OpenAI、Google 和 Anthropic 无隶属关系。
