<p align="center"><a href="README.md">English</a> &nbsp;·&nbsp; <strong>简体中文</strong></p>

<h1 align="center">Agent Orbit · 星轨</h1>
<p align="center">
  还剩多少额度？哪个任务在等你？抬眼就能看到。<br>
  <sub>macOS 14 及以上 &nbsp;·&nbsp; Apple 芯片 &nbsp;·&nbsp; MIT</sub>
</p>

<p align="center">
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/Agent-Orbit-macOS-arm64.dmg"><strong>下载 Mac 版 3.0.0</strong></a> &nbsp;·&nbsp;
  <a href="#快速安装">快速安装</a> &nbsp;·&nbsp;
  <a href="docs/zh-CN/AgentCapabilities.md">支持范围</a> &nbsp;·&nbsp;
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/tag/v3.0.0">版本说明</a>
</p>

![星轨 3.0 的刘海概览，显示 ChatGPT、Gemini、Claude 剩余额度、重置倒计时和用量趋势。模拟数据。](docs/images/v3/notch.jpg)

<p align="center"><sub>展示图采用英文界面和模拟数据。榜单中的模型、机构、名次和分数均为虚构。应用支持简体中文和英文。</sub></p>

## 四种形态，随时切换

**刘海**　点击展开概览，正在执行任务和仍在运行的客户端排在前面。服务超过三个时，横滑或滚动就能看到其余卡片。空闲时把鼠标移到刘海上，正在运行的应用图标会围着黑洞旋转。

![待机时，正在运行的服务围绕黑洞旋转。](docs/images/v3/orbit.jpg)

| 边缘停靠 | 菜单栏 |
| --- | --- |
| ![边栏展开后，悬停查看 ChatGPT 额度、任务和缓存。模拟数据。](docs/images/v3/edge.jpg) | ![菜单栏显示实时输出速度，展开后查看今日用量和服务。模拟数据。](docs/images/v3/menu.jpg) |
| 点击小圆环展开边栏。悬停在图标上看详情，单击返回对应客户端。底部箭头可以在边栏旁打开概览。 | 最多选三项指标常驻。单击黑洞看今日趋势和剩余额度，右键打开设置。 |

**独立窗口**　把最近任务、今日用量和剩余额度放在一起看。从其他形态点面板里的黑洞，可以临时打开主窗。点红色关闭按钮或按 **⌘W** 回到原形态。想常驻 Dock，在「设置 → 显示方式」里选「独立窗口」。

![独立窗口里的用量曲线、额度圆环、最近任务和今日用量分布。模拟数据。](docs/images/v3/window.jpg)

边缘停靠、菜单栏和独立窗口在 macOS 26 上使用液态玻璃，macOS 14 和 15 上使用系统毛玻璃，三者都遵循「降低透明度」设置。

## 哪天用得最多

在独立窗口中选择 **Token → 近 1 年 → 热力**。每列一周，每格一天。悬停查看日期和用量，选中某个服务就能单独查看它的使用情况。还可以切换折线、柱状和天际线。

![年度热力图显示每天的 Token，底部列出缓存命中与未命中。模拟数据。](docs/images/v3/heatmap.jpg)

- **缓存命中率**按有缓存明细的输入 Token 加权计算。缺失的样本不计入分母。
- **实时速度**优先看近 10 秒平均输出。只有消耗增量时显示近一分钟总用量。任务平均消耗包含输入和等待时间。
- **任务提醒**覆盖完成、异常、权限和等待回答，具体取决于客户端。点提醒回到原应用处理，打开任务查看可用的输入、输出、缓存与子任务明细。

[用量统计口径](docs/zh-CN/LocalUsage.md) · [任务提醒与接入](docs/zh-CN/Tasks.md)

## 按任务挑模型

「排行榜」默认用 [Epoch AI 的 ECI](https://epoch.ai/eci) 比较综合能力，用 [Arena 编程任务](https://arena.ai/leaderboard/agent/code) 比较实际会话表现。想知道人们更喜欢哪个回答，可以切到对话偏好榜。前端、复杂问题、中文、数学、视觉都有独立分类，还能按开放权重或开源许可筛选。

![模型排行榜界面演示。模型名称、机构、名次和分数均为虚构。](docs/images/v3/rankings.jpg)

页面打开期间每小时检查更新。点模型看评分区间，点来源打开原榜。[排行榜口径与来源](docs/zh-CN/Rankings.md)

## 快速安装

1. **下载并打开** [Agent Orbit.dmg](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/Agent-Orbit-macOS-arm64.dmg)。升级前先在齿轮菜单退出旧版 Agent Island 或 Agent Orbit。
2. **拖到右侧的「应用程序」**。拷贝完成后推出安装盘，从「应用程序」打开 Agent Orbit。升级会沿用原有用量记录和语言设置。
3. **把鼠标移到刘海，单击星轨**。没有可见的客户端、也没有任务时，星轨只在悬停时出现。刘海模式不占用 Dock。没有实体刘海时，重新打开 Agent Orbit 即可调出面板。

> [!IMPORTANT]
> 发行包使用本地临时签名，未经 Apple 公证。若 macOS 提示无法验证开发者，先核对下载来源和 [SHA-256](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/SHA256SUMS.txt)。确定信任后，可按 [Apple 指南](https://support.apple.com/zh-cn/102445) 在「系统设置 → 隐私与安全性」中选择「仍要打开」。若提示文件损坏或检测到恶意软件，请停止安装。

### 按需开启

- **识别桌面聊天和权限请求**　到「系统设置 → 隐私与安全性 → 辅助功能」允许 Agent Orbit。需要同步 Gemini 时，打开桌面版「设置 → 用量限额」。
- **在后台刷新 Gemini**　下载 [Gemini 同步组件 1.4.4](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/Agent-Orbit-Gemini-macOS-arm64.zip)，解压后双击安装器。首次安装还需在 Chrome 里加载一次。已有扩展只需更新后点「重新加载」。[查看图文步骤 →](docs/zh-CN/Gemini.md)

<details>
<summary><strong>校验下载或自行构建</strong></summary>

将安装包和校验清单放在同一目录，在该目录运行以下命令。只下载主应用时，检查 DMG 对应的这一行即可。

```bash
grep '  Agent-Orbit-macOS-arm64.dmg$' SHA256SUMS.txt | shasum -a 256 -c -
```

下载两个安装包后，可以直接运行 `shasum -a 256 -c SHA256SUMS.txt`。自行构建需要 Apple 命令行工具，在仓库根目录执行 `bash build.sh`，解压 `build/Agent-Orbit.zip` 即可。详见[构建与测试](docs/zh-CN/Development.md)。

</details>

## 客户端支持

概览展示本机检测到的应用、已连接或已有用量的服务。退出客户端后，历史记录仍可查询。横线表示暂时没有读数。普通聊天可能按周额度变化换算，部分服务的今日消费按余额下降估算。

| 服务 | 查看详情 |
| --- | --- |
| ChatGPT / Codex、Claude、Gemini / Antigravity | [套餐额度](docs/zh-CN/Plans.md) · [本机记录](docs/zh-CN/LocalUsage.md) |
| DeepSeek | [Harness 历史、API 余额、账单与可选转发](docs/zh-CN/DeepSeek.md) |
| Grok、Kimi、MiniMax、千问、智谱 | [命令行记录、套餐与 API](docs/zh-CN/Plans.md) |
| 豆包、腾讯、百度千帆 | [客户端与订阅页](docs/zh-CN/ProviderComparison.md) |

**[各服务支持范围与真机验证](docs/zh-CN/AgentCapabilities.md)**

<details>
<summary>核对 Codex 账户、Claude 和 Gemini 普通聊天的用量</summary>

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

**核对 Gemini 用量**　Gemini 栏、底部合计和 Token 图表都包含普通聊天、Antigravity 和 Gemini CLI 的用量。切换到 Antigravity 后，该栏只显示本机当天记录的 Antigravity 用量，底部合计与图表保持不变。任务列表分别显示 Gemini 普通聊天和 Antigravity 的用量。Antigravity 按用户输入归组，累加 Gemini 模型的输入、缓存读取和输出。同一模型步骤只计一次。Gemini 应用与 Antigravity 有各自的[基础额度](https://support.google.com/googleone/answer/14534406?hl=en)，可在概览分开查看。Antigravity 需要已登录的 [agy 命令行工具](https://antigravity.google/docs/cli/commands/usage/)，其登录状态与浏览器相互独立。要匹配会员，请安装或更新到 [Gemini 扩展 1.4.4](docs/zh-CN/Gemini.md#从旧版扩展更新)。

**普通聊天的换算方式**　周额度已用百分比乘以每周参考值。Pro 为 2.58 亿、Ultra 5× 为 12.91 亿、Ultra 20× 为 51.64 亿 Token。只在确认对应档位后换算，5 小时额度不参与。已记录的用量保留当时的基准。

如果显示「Ultra ↗」，点标识可在 Chrome 打开 Google One 核对[当前方案](docs/zh-CN/Gemini.md#核对-ultra-档位)。无法确认倍率时仍显示 Ultra，并保留已记录用量和日志提供的 Token。

[Google 按算力限制用量](https://support.google.com/gemini/answer/16275805?hl=zh-Hans)。以上数值是应用采用的参考基准，当前数据源没有普通聊天逐条 Token 计数。首次读取时按本周可匹配的聊天均分已用量，之后按每次新增的百分点分摊。同一百分比下有新回复时，最近一笔会重新分配，周合计保持不变。任务归属到开始时间，缺少任务时间时按读数时间计入。换算结果可能偏离实际消耗。

**横线表示暂时没有可用数据。** 普通聊天尚未读到有效消耗，或其他客户端无法匹配任务编号时，单条任务会显示横线。

</details>

## 隐私与资源占用

原有三个客户端的任务识别和用量汇总在本机完成，无需录屏或填写 API 密钥。应用读取本地任务标题和会话用量，在用户缓存目录中保存文件标识、进度、按小时汇总的计数和任务编号。Gemini 和 Claude 普通聊天的周额度变化和任务时间保存在本机偏好设置中。为区分 Claude 的组织，应用还保存一段组织标识摘要。读取压缩归档时会短暂调用 ChatGPT 自带的 Node 进程。刷新 ChatGPT 额度或打开多日用量页时，应用可能通过已登录的 ChatGPT 客户端发起只读查询。账户累计和日记录仅在内存中临时保留。可选的 Gemini 扩展使用 Chrome 现有的登录状态查询 Google。核对 Antigravity 与 Gemini 是否使用同一账号时，插件仅在本机内存中比对临时摘要，不保存邮箱。核对 Ultra 时只识别 Google One 当前方案的标题。

星轨自动读取已识别客户端的本机会话用量和任务状态。可以在服务设置中停用。官方接口、额度查询命令和订阅网页按用户选择访问。手动添加的密钥保存在本机钥匙串。DeepSeek 用量数据库保存计数、时间和去重标识，不保存账单原文或对话正文。转发默认关闭，开启后客户端的请求、密钥和回复会经过星轨的内存。详见[查询方式与隐私](docs/zh-CN/Plans.md#查询方式与隐私)和[转发与停用说明](docs/zh-CN/DeepSeek.md)。

新增服务的任务日志仅保存来源、状态、时间、编号摘要和计数。启用服务后可通过本机接口接收[任务状态](docs/zh-CN/Tasks.md)。

识别权限时，应用在本机读取目标窗口、会话标题和相关控件。选择题只在内存中跟踪请求编号，不保存问题正文或答案。

面板展开时使用系统玻璃材质和 Core Animation。任务列表只绘制可见行及相邻缓冲行，更新内存读数和概览用量时只重画对应区域。收起后释放大图层和滚动视图。macOS 可能保留字体、绘图缓存和空闲内存页。测量方法见 [构建与测试](docs/zh-CN/Development.md)。

<details>
<summary><strong>常见问题与卸载</strong></summary>

**更新后，辅助功能开着却无法识别聊天怎么办？**

本版发行包和本地构建使用临时签名。更新后，macOS 可能仍保留旧授权。在辅助功能列表中用「−」移除原条目，再用「＋」添加当前安装位置的 Agent Orbit.app 并开启。

**为什么 Gemini 的数字没有跟着更新？**

在概览中点 Gemini 旁的刷新图标。确认 Chrome 正在运行，扩展所在的浏览器个人资料与桌面客户端使用同一 Google 账号。没有 Gemini 任务时不会定时查询，可以手动刷新。详见[同步与排查](docs/zh-CN/Gemini.md#连接排查)。

**如何卸载？**

在设置里退出应用，再将 Agent Orbit.app 移到废纸篓。可在系统设置中移除辅助功能授权。若安装过扩展，按[移除扩展与本机组件](docs/zh-CN/Gemini.md#移除扩展与本机组件)清理对应文件。

</details>

## 开发与许可

[构建与测试](docs/zh-CN/Development.md) · [Swift 源码](Sources/) · [Chrome 扩展与本机通信](Browser/) · [3.0 界面展示](docs/images/v3/)

项目采用 [MIT 许可证](LICENSE)。客户端图标来自 LobeHub，随附[原始许可](Assets/Lobe-LICENSE.txt)。压缩任务日志使用 [Zstandard 解码器](Vendor/zstd/LICENSE)。Agent Orbit 是独立项目，与 OpenAI、Google 和 Anthropic 无隶属关系。
