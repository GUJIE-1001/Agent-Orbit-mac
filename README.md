<p align="center">
  <img src="docs/images/icon.png" width="88" height="88" alt="Agent Island 应用图标">
</p>

<h1 align="center">Agent Island</h1>

<p align="center">
  <strong>在 MacBook 刘海两侧，查看 AI 剩余额度、重置倒计时和后台任务。</strong>
  <br>
  <sub>v1.3　·　macOS 14+　·　Apple silicon　·　Swift + AppKit　·　MIT</sub>
</p>

<p align="center">
  <a href="#主要功能">主要功能</a>　·　
  <a href="#快速安装">快速安装</a>　·　
  <a href="#使用方法">使用方法</a>　·　
  <a href="#客户端支持">客户端支持</a>　·　
  <a href="docs/Gemini.md">Gemini 后台同步</a>
</p>

<!-- 首页效果图。替换 docs/images/overview.png 即可更新，建议保留宽屏比例并使用示例数据。 -->
![Agent Island 原生黑工作台、收起时的额度和倒计时、Codex 完成提醒与低额度提醒](docs/images/overview.png)

<p align="center"><sub>左侧为展开的工作台，右侧依次为收起、任务完成和额度不足。界面由 1.3 版离屏渲染，使用示例数据。</sub></p>

## 主要功能

让 Codex 在后台导出图表，切去写文档。任务完成时，刘海会短暂显示任务名和用时。点「打开」就能回到对应客户端。如果没有任务，屏幕上也看不到任何客户端，刘海两侧会自动隐藏。

- **额度和倒计时**　收起时，左侧显示当前客户端与剩余比例，右侧显示距重置还有多久。展开后可同时查看 5 小时和每周额度。
- **任务与提醒**　查看正在运行的任务和最近结束的 12 条记录。完成或失败时提醒，主动取消不弹完成提示。演示或共享屏幕时可隐藏任务标题。
- **低额度提醒**　剩余比例降到 10% 或以下时提示。点「提醒我」，到重置时间再通知一次。
- **系统内存**　展开后每 3 秒更新整台 Mac 的内存使用量与压力。点开可看联动内存和压缩内存，收起即停止采样。
- **两种外观**　可选原生黑或液态玻璃。面板根据系统提供的屏幕安全区域定位，给摄像头留出空间。

<details>
<summary><strong>展开对比两种外观，查看设置与内存明细</strong></summary>

<!-- 单张截图在 docs/images/ 下，使用仓库相对路径。 -->
<p align="center">
  <img src="docs/images/dashboard.png" width="45%" alt="原生黑工作台，条形额度进度">
  &nbsp;&nbsp;
  <img src="docs/images/glass.png" width="45%" alt="液态玻璃工作台，环形额度进度">
</p>

<p align="center">
  <a href="docs/images/settings.png">外观与设置</a>　·　
  <a href="docs/images/memory.png">内存明细</a>　·　
  <a href="docs/images/compact.png">收起</a>　·　
  <a href="docs/images/complete.png">任务完成</a>　·　
  <a href="docs/images/low.png">低额度提醒</a>
</p>

</details>

## 快速安装

当前提供源码构建，适用于 **Apple 芯片 Mac 和 macOS 14 或更高版本**。推荐使用带刘海的 MacBook。主应用只需 Apple 命令行工具，Chrome 扩展按需安装。

### 1. 获取源码

用 GitHub Desktop 克隆仓库，或在 GitHub 上选择 **Code → Download ZIP** 并解压。打开项目根目录的终端，确认当前目录能看到 `build.sh` 和 `Sources/`。

如果还没有安装 Xcode Command Line Tools，先运行 `xcode-select --install`，等安装完成再继续。

### 2. 构建并打开

```bash
bash build.sh
open -R build/Agent-Island.zip
```

在 Finder 中双击选中的压缩包，把解压出的 **Agent Island.app** 移到个人应用程序目录 `~/Applications/`，然后双击启动。若目录不存在，先在个人主目录中新建 `Applications` 文件夹。

> [!TIP]
> Agent Island 没有 Dock 图标。首次启动时，先把 ChatGPT、Gemini 或 Claude 的窗口放到内屏桌面上，再看刘海两侧。即使当前处于隐藏状态，再次打开 Agent Island.app 也能直接调出工作台。

### 3. 按需开启功能

- **聊天状态识别**　右键点刘海两侧，开启「辅助功能 · 聊天状态和用量页」，再到「系统设置 → 隐私与安全性 → 辅助功能」允许 Agent Island。此权限用于识别聊天控件、读取已打开的 Gemini 用量页和接收窗口变化通知。
- **Gemini 后台额度**　按 [Chrome 扩展安装指南](docs/Gemini.md) 配置一次。之后可以关闭 Gemini 用量页，保留 Chrome 在后台运行。

## 使用方法

| 想做什么 | 如何操作 |
| --- | --- |
| 打开或收起工作台 | 点刘海任意一侧展开。点左上角或面板外部收起。 |
| 切换客户端 | 点工作台里的客户端行，将它放到顶部主卡。 |
| 更新额度 | 点右上角刷新当前主卡。点主卡标题可前往对应用量页面。 |
| 查看任务 | 在任务区滚动。点「最近结束」切换记录，点任务行打开对应客户端。 |
| 预览提醒 | 进入齿轮设置，点「测试完成」或「测试低额度」。预览不会发送聊天消息。 |
| 退出应用 | 点设置底部的「退出插件」。应用不会自行添加登录项。 |

**哪些时候会显示？** 当前客户端可见时优先跟随它。切到其他软件或最小化客户端后，只要还有任务，就继续显示运行中任务的额度。没有任务时，分屏中仍可见的客户端会保留显示。所有客户端都不可见时，最后一条完成提醒约 6 秒后收起，菜单栏恢复可点击。

## 客户端支持

| 客户端 | 额度 | 任务 |
| --- | --- | --- |
| ChatGPT / Codex | 统一显示一组可读额度和重置时间 | 读取 Codex 任务记录，普通聊天仅能识别部分状态 |
| Gemini | 可通过 Chrome 后台同步，或读取桌面端「设置 → 用量限额」 | 通过本地事件区分生成、完成、取消与异常结束 |
| Claude | 客户端提供可读用量记录时显示，否则提供「查看用量」入口 | 开启辅助功能后识别生成和结束状态，极短回复可能漏报 |

额度取决于账号和客户端实际提供的数据。**横线表示暂无有效读数，不能按 0% 理解。** 套餐标签有默认值，不能用于确认订阅。客户端升级、日志格式或网页接口变化可能影响识别。

## 隐私与资源占用

任务识别在本机完成，无需录屏或填写 API 密钥。应用会读取相关客户端的本地记录和任务标题。刷新 ChatGPT 额度时可能调用客户端自带的查询程序。可选的 Gemini 扩展使用 Chrome 已有的登录状态查询 Google，用量同步不会打开标签页或切换焦点。

一次 30 秒的本机采样中，1.3 版主应用在面板收起、有一个 Codex 任务时，物理内存约 **12.3 MiB**，平均 CPU 约 **0.35%**。数据仅供参考，未计入 Chrome 和独立通信进程。

<details>
<summary><strong>常见问题与卸载</strong></summary>

**更新后，辅助功能开着却无法识别聊天怎么办？**

源码构建使用本地临时签名。重新构建后，macOS 可能仍保留旧授权。在辅助功能列表中用「−」移除原条目，再用「＋」添加当前安装位置的 Agent Island.app 并开启。

**为什么 Gemini 的数字没有跟着更新？**

查看齿轮设置中的 Gemini 连接状态。确认 Chrome 正在运行，扩展所在的浏览器个人资料与桌面客户端使用同一 Google 账号。没有 Gemini 任务时不会定时查询，可以手动刷新。详见[同步与排查](docs/Gemini.md#连接排查)。

**如何卸载？**

在设置里退出应用，再将 Agent Island.app 移到废纸篓。可在系统设置中移除辅助功能授权。若安装过扩展，按[移除扩展与本机组件](docs/Gemini.md#移除扩展与本机组件)清理对应文件。

</details>

## 开发与许可

[构建与测试](docs/Development.md) · [Swift 源码](Sources/) · [Chrome 扩展与本机通信](Browser/) · [界面图库](docs/images/)

项目采用 [MIT 许可证](LICENSE)。客户端图标来自 LobeHub，随附[原始许可](Assets/Lobe-LICENSE.txt)。Agent Island 是独立项目，与 OpenAI、Google 和 Anthropic 无隶属关系。
