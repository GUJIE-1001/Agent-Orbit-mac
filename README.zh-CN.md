<p align="center"><a href="README.md">English</a> &nbsp; / &nbsp; <strong>简体中文</strong></p>

<h1 align="center">星轨 · Agent Orbit</h1>
<p align="center">
  <strong>五个 Agent 同时工作，一眼看出谁在等你。</strong><br>
  在 Mac 上看实时输出、处理授权与提问，按项目看清 Token 去向。
</p>
<p align="center">
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.2.0/Agent-Orbit-macOS-arm64.dmg"><img alt="下载 Mac 版星轨" src="https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD_Mac_%E7%89%88-v3.2.0-1c747b?style=for-the-badge&amp;logo=apple&amp;logoColor=white"></a>
</p>
<p align="center"><sub>macOS 14+ &nbsp; · &nbsp; Apple silicon &nbsp; · &nbsp; Swift / AppKit / Metal &nbsp; · &nbsp; Build 38</sub></p>

<p align="center">
  <a href="#install">安装与升级</a> &nbsp; · &nbsp;
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/tag/v3.2.0">更新说明</a> &nbsp; · &nbsp;
  <a href="docs/zh-CN/AgentCapabilities.md">19 家服务</a> &nbsp; · &nbsp;
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.2.0/SHA256SUMS.txt">SHA-256</a>
</p>

![脉冲星河里的五个模拟 Agent 围绕中心恒星实时输出](docs/images/v3.2/galaxy-window.jpg)

<p align="center"><sub>脉冲星河 · 五个模拟客户端。本文所有预览均使用模拟数据。</sub></p>

## 哪个 Agent 在等你？

Codex 在跑测试，Gemini 还在写代码，Claude 需要你确认一条命令。打开「战报」下方的**脉冲星河**，切到全屏。每个光点代表一个 Agent，沿着亮起的光丝就能找到待处理的请求。

| 🔴 需要授权 | 🟡 等你回答 |
| :---: | :---: |
| ![Claude 的红色光丝延伸到权限请求](docs/images/v3.2/galaxy-approval.jpg) | ![DeepSeek 旁的黄色分支与提问框](docs/images/v3.2/galaxy-question.jpg) |
| 看清操作内容，再选「允许」或「拒绝」。 | 直接选择答案，或输入自己的回复。 |

**绿灯跳动**表示任务完成，点击光点即可回到原客户端验收。**红黄交替**表示任务失败或额度用尽。按 **Esc** 返回普通窗口，提醒继续从刘海弹出。

只有能核验的桌面请求或主动接入的 [CLI 钩子](docs/zh-CN/Tasks.md) 才提供原地操作。每次授权或回复都需要你亲自点击。无法核验时，回原客户端处理。

## 从一次会话，看清整个项目

| **01　下次什么时候重置？** | **02　哪些任务在同时跑？** |
| :--- | :--- |
| ![概览中的额度、输出速度与任务](docs/images/v3.2/glass-zh-overview.jpg) | ![多服务并行时间轴](docs/images/v3.2/light-zh-parallel.jpg) |
| 看额度、重置倒计时、实时输出速度和运行中的任务，点进会话还能查看细节。 | 切换最近 **24 小时**或 **7 天**，阴影标出多个 Agent 同时工作的时段。 |
| **03　哪个项目用得最多？** | **04　换成 API 要多少钱？** |
| ![按 Token 从高到低排列的项目](docs/images/v3.2/glass-zh-projects.jpg) | ![本月 API 价格与订阅费对比](docs/images/v3.2/warm-zh-value.jpg) |
| 不同工具访问同一个可核实的项目根目录时，用量合并统计。缺少路径的记录保留在「未归类」。 | 按本周、本月、今年或全部查看。Gemini 与反重力各自显示额度，共用的月费只计一次。 |

**如何读这些数字**　API 价格由记录到的 Token 折算，模型匹配、缺失时的参考价和自定义月费会影响对比结果。实际扣款以服务商账单为准。缺失的读数保留为空。[用量统计口径](docs/zh-CN/LocalUsage.md) · [连接订阅](docs/zh-CN/Plans.md)

## 把高光时刻做成一张战报

切换**近 7 天、近 30 天、近一年或全部**，看看哪天用量最高、最常用哪个模型、哪个项目最忙、最长连续活跃了多少天。从 **13 款插画**和图表里选一张，复制或保存 PNG。战报封面和自己的头像可以分开选。

<p align="center">
  <img width="24%" src="docs/images/v3.2/poster-gpt-zh.jpg" alt="GPT 年度模拟战报">
  <img width="24%" src="docs/images/v3.2/poster-claude-zh.jpg" alt="Claude 年度模拟战报">
  <img width="24%" src="docs/images/v3.2/poster-deepseek-zh.jpg" alt="DeepSeek 年度模拟战报">
  <img width="24%" src="docs/images/v3.2/poster-glm-zh.jpg" alt="GLM 年度模拟战报">
</p>

<details>
<summary><strong>展开看战报编辑器和分享范围</strong></summary>

![战报编辑器、封面选择和个人纪录](docs/images/v3.2/dark-zh-recap.jpg)

插画战报为 1080 × 1920。可选要显示的指标，分享前先看预览。昵称只在本机显示。Git 记录来自本机历史和 GitHub 远程跟踪分支，未拉到本地的内容可能缺失。这里统计的是提交次数，一次推送可以包含多次提交。

</details>

## 五种形态，随时看一眼

| 刘海 | 菜单栏 | 侧边停靠 | 悬浮球 |
| :---: | :---: | :---: | :---: |
| ![刘海面板](docs/images/v3.1/notch.jpg) | ![菜单栏](docs/images/v3.1/menu-compact.jpg) | ![侧边停靠](docs/images/v3.1/edge-dock.jpg) | ![悬浮球](docs/images/v3.1/orb-active.jpg) |
| 随手看额度 | 快看今日用量 | 贴在屏幕侧边 | 拖到编辑器旁边 |

打开**独立窗口**查看完整仪表盘、[模型排行榜](docs/zh-CN/Rankings.md)和[用量图表](docs/images/v3.1/skyline-glass.jpg)。可在设置中切换玻璃、浅色、深色、暖色。四个小界面均可直达全屏脉冲星河。上方小界面截图来自 3.1 版。

## 支持的工具与范围

**19 家服务** · ChatGPT / Codex、Claude、Gemini、反重力、DeepSeek、Grok、Kimi、MiniMax、千问、智谱 GLM、豆包、腾讯 TokenHub / CodeBuddy、WorkBuddy、百度千帆、Hermes、OpenClaw、OpenCode、Cursor 和 GitHub Copilot。

有的服务能读到余额，却没有会话记录。各端的额度、速率、上下文和任务支持见[能力对照表](docs/zh-CN/AgentCapabilities.md)。[逐家数据来源](docs/zh-CN/ProviderComparison.md)区分实机核对和模拟验证。

- **默认保存在本机**　历史和个人资料保存在这台 Mac 上，手动填写的 API 密钥放入钥匙串。应用沿用 `local.clearlove.AgentIsland` 标识，升级时沿用原有数据位置。
- **连接由你选择**　刷新服务和排行榜时可能联网。[Chrome 扩展](docs/zh-CN/Gemini.md)支持指定页面。[DeepSeek 本地中继](docs/zh-CN/DeepSeek.md)默认关闭。星轨不复制浏览器 Cookie，也不开隐藏标签页采集用量。

<a id="install"></a>
## 安装与升级

1. 使用 **macOS 14 或更高版本的 Apple 芯片 Mac**，下载 [Mac 安装盘](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.2.0/Agent-Orbit-macOS-arm64.dmg)和 [SHA256SUMS.txt](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.2.0/SHA256SUMS.txt)，打开前先校验文件。
2. 退出星轨或旧版 Agent Island。打开 DMG，将 **Agent Orbit** 拖入「应用程序」，选择替换，保留原来的偏好和缓存。推出安装盘，从「应用程序」启动。
3. 首次使用时，选择头像并取一个本机昵称。点击「管理服务」接入工具。如需操作受支持的桌面端控件，在「系统设置 → 隐私与安全性 → 辅助功能」中允许星轨访问。
4. 如需支持的 Gemini 刷新和订阅页读取，按[接入说明](docs/zh-CN/Gemini.md)安装可选的 [Chrome 扩展 1.4.4](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.2.0/Agent-Orbit-Gemini-macOS-arm64.zip)。本机会话统计可独立使用。

> [!IMPORTANT]
> 当前版本采用临时签名，未经 Apple 公证。如果 macOS 拦截启动，请先查看 [Apple 说明](https://support.apple.com/zh-cn/102445)。升级后如桌面提醒失效，可在辅助功能中重新添加应用。

<details>
<summary><strong>校验下载文件和从源码构建</strong></summary>

在同时存有 DMG 和校验文件的目录运行第一条命令。若从源码构建，安装 Apple 命令行工具后，在仓库根目录执行其余命令。

```sh
grep '  Agent-Orbit-macOS-arm64.dmg$' SHA256SUMS.txt | shasum -a 256 -c -

bash test.sh
bash verify.sh
bash build.sh
```

构建结果在 `build/Agent-Orbit.zip`。[开发指南](docs/zh-CN/Development.md) · [任务接入](docs/zh-CN/Tasks.md)

卸载时先退出应用，再移入废纸篓并移除辅助功能条目。装过扩展的用户可查看[扩展卸载步骤](docs/zh-CN/Gemini.md)。

</details>

## 仓库与源码导航

| 模块 | 入口 |
| --- | --- |
| 应用生命周期与五种形态 | [主控制器](Sources/Controller.swift) · [显示形态](Sources/Presentation.swift) · [独立窗口](Sources/Workspace.swift) |
| 实时场景与提醒 | [脉冲星河](Sources/PulseStage.swift) · [渲染](Sources/PulseScene.swift) · [审批](Sources/ApprovalInbox.swift) · [CLI](Tools/orbit-task.swift) |
| 用量、项目与订阅 | [索引](Sources/Tokens.swift) · [用量复盘](Sources/UsageReview.swift) · [价格对比](Sources/ModelPricing.swift) |
| 战报与导出 | [战报](Sources/Recap.swift) · [本地 Git](Sources/RecapGit.swift) · [海报排版](Sources/RecapPoster.swift) |
| 构建与验证 | [测试](Tests/) · [浏览器扩展](Browser/) · [源码地图](docs/zh-CN/Development.md) · [模拟截图](docs/images/v3.2/) |

## 许可与致谢

[MIT 许可](LICENSE) · [LobeHub 服务图标](Assets/Lobe-LICENSE.txt) · [Zstandard](Vendor/zstd/LICENSE) · [插画及参考署名，含 ZipZipPipe](Assets/Recap/Credits.txt)

部分本地统计设计参考了 [token-monitor](https://github.com/Javis603/token-monitor)。星轨是独立项目，与上述服务商无隶属关系。
