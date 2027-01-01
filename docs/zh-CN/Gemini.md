[English](../Gemini.md) · **简体中文**

[← 返回 Agent Orbit](../../README.zh-CN.md)

# Gemini 后台同步

<p>
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/Agent-Orbit-Gemini-macOS-arm64.zip"><strong>↓ 下载 Chrome 同步组件 1.4.4</strong></a>　 ·　
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/SHA256SUMS.txt">SHA-256</a>　 ·　
  <a href="#从旧版扩展更新">从旧版升级</a>
</p>

**星轨 3.0.0**　上方的 1.4.4 组件支持 Gemini 后台用量和 [Grok 等其他服务的订阅网页](Plans.md#订阅网页)。安装器仍叫 Agent Orbit Gemini.app。只使用新增服务的 API、CLI、账单或本机日志时无需安装组件。

**可选组件**　需要 Apple 芯片 Mac、macOS 14 或更高版本和 Google Chrome。主应用可独立使用。只需偶尔同步时，允许 Agent Orbit 使用辅助功能，打开 Gemini 桌面版「设置 → 用量限额」即可。

安装后，Agent Orbit 会在 Gemini 桌面任务开始、进行中和结束后查询额度。Gemini 网页和用量设置页都可以关闭，**Chrome 需要保持运行**，可以最小化。

## 初次安装

先[安装并打开 Agent Orbit](../../README.zh-CN.md#快速安装)。在准备用于同步的 Chrome 个人资料中登录 Gemini，确认默认 Google 账号与桌面版一致。

### 1. 双击安装器

解压 ZIP，打开 **Agent Orbit Gemini.app**，点「安装或更新」。文件就位后点「复制目录」。它只为当前 Mac 用户放置扩展文件、通信程序并注册 Chrome 本机通信服务，无需安装 Python 或编译工具。

<p align="center"><img src="../images/gemini-install.jpg" width="285" alt="Gemini 安装器，点右下角的安装或更新"></p>

安装器和本机通信程序采用临时签名，未经 Apple 公证。如遇无法验证开发者的提示，请先[核对文件与来源](../../README.zh-CN.md#快速安装)，再参考 [Apple 的说明](https://support.apple.com/zh-cn/102445)。

### 2. 在 Chrome 加载扩展

1. 在地址栏输入 `chrome://extensions/` 并回车，开启右上角的「开发者模式」。
2. 点「加载已解压的扩展程序」。按 **⌘⇧G**，粘贴以下目录，回车确认，再点「选择」。

   ```text
   ~/Library/Application Support/Agent Island/GeminiBridge
   ```

3. 确认「Agent Orbit · 用量同步」已启用，版本为 **1.4.4**。旧版显示「Agent Orbit · Gemini 用量」1.1.3。只在一个 Chrome 个人资料里加载该目录。更新沿用旧目录名 `Agent Island`，请保持原名。

[Chrome 官方加载指南](https://developer.chrome.com/docs/extensions/get-started/tutorial/hello-world?hl=zh-cn#load-unpacked)

### 3. 验证第一次同步

关闭 Gemini 的用量页，在 Agent Orbit 概览中点 Gemini 旁的刷新图标，查看更新时间和额度。无需发送聊天消息。

## 从旧版扩展更新

退出旧安装器，下载并解压新版 ZIP，双击 **Agent Orbit Gemini.app** 并点「安装或更新」。在 `chrome://extensions/` 找到原有的 Agent Island 或 Agent Orbit 扩展，点卡片上的「重新加载」，核对版本后回到概览刷新一次。

1.4.4 沿用原扩展 ID 和通信路径，使用 `activeTab` 与 `scripting` 权限。遇到版本更高、文件冲突或不完整的旧安装时，安装器会停止。请先核对下方列出的三个安装位置，保留自己的文件。

## 核对 Ultra 档位

Gemini 已返回具体档位时无需操作。只显示「Ultra ↗」时，请先确认已为 Agent Orbit 开启辅助功能，Chrome 当前个人资料的默认 Google 账号与 Gemini 一致。点会员标识后，保持 Google One 的方案页位于前台，等「当前计划」加载完成，再打开概览。切换档位后可再次点标识核对。

插件只在点按后短暂检查前台 Chrome 的 Google One 方案页，读取当前计划标题。优先看 5× 或 20×，也可使用标题中与 Ultra 一同出现的套餐容量。[Google 的方案说明](https://support.google.com/googleone/answer/16476748?co=GENIE.Platform%3DDesktop&hl=zh-hant)列出 5× 对应 20 TB、20× 对应 30 TB。忽略定价、升级选项和其他存储空间。没有明确标题、信息冲突或家庭成员看不到方案时，保留 Ultra。仅在每周重置时间相同且套餐仍为 Ultra 时复用确认结果。Google One 的核对只读取套餐标题，无法排除不同 Chrome 个人资料之间的所有错配。

## 查看 Antigravity 额度

在概览点 Gemini 旁的双向箭头。该视图使用 [Antigravity CLI 的用量命令](https://antigravity.google/docs/cli/commands/usage/)，无需 Chrome 扩展。若提示登录，可在终端运行 `agy login`。使用 Gemini 自带命令行工具时可运行 `/Applications/Gemini.app/Contents/Helpers/agy login`。按 Google 提示完成登录，再刷新该栏。两个服务的剩余比例和重置时刻分别读取。

- 使用扩展 1.1.3 或更新版本时，若 Gemini 和 Antigravity CLI 登录同一 Google 账号，两个视图显示同一会员名。账号不同、未登录或无法核对时，只显示 Antigravity 自己提供的会员名，缺失则隐藏标识。切换账号后先刷新 Gemini，再切到 Antigravity 刷新一次。
- Antigravity 栏的「今日 Token」只统计本机当天日志中的 Gemini 模型调用。已有有效历史、当天未记录调用时显示 0M。没有可用日志时显示横线。切回 Gemini 或进入 Token 页，可以看到合并值。

## 什么时候会刷新

| 状态 | 行为 |
| --- | --- |
| 开始生成 | 识别到桌面任务后查询一次 |
| 任务进行中 | 通常每 8 秒一次，持续超过 10 分钟后每 30 秒，超过 30 分钟后每 2 分钟 |
| 任务结束 | 约 2 秒后再查询一次，短时间内多次结束会合并 |
| 没有任务 | 收起时不定时查询。打开概览或切回 Gemini 时，若尚未取得账号比对标记或读数超过 15 分钟，可触发一次补查，自动补查至少间隔 15 分钟 |
| 请求受限或失败 | 延后查询，服务端返回的重试时间优先 |

多个任务共用一次查询，相邻请求通常至少间隔 3 秒。显示的是**剩余比例**，重置时刻按 Mac 本地时区换算。服务端可能稍后才记入消耗。

## 连接排查

| 排查项 | 检查方法 |
| --- | --- |
| 等待 Chrome 扩展连接 | 确认 Chrome 正在运行，扩展已启用，并且加载的是上述目录。点扩展卡片上的重新加载图标，再回到概览手动刷新。 |
| 检查 Gemini 登录 | 在安装扩展的 Chrome 个人资料中打开 Gemini，确认已登录并能查看用量。 |
| 核对 Chrome 账号 | 浏览器和桌面端的每周重置时间相差至少 3 分钟时，主应用会拒绝新读数。确认默认账号后，打开桌面端用量页重新同步。这个检查只能发现部分账号错配。 |
| 用量查询受限 | 等待冷却结束，避免反复点击刷新。 |
| 用量格式已变化 | 网页数据结构可能已变动。可暂时使用桌面端用量页同步。 |

## 权限与移除

扩展使用 Chrome 现有的登录状态访问 `gemini.google.com`，从 `www.gstatic.com` 读取网页查询所需的静态资源。它不申请浏览历史、所有网站或 Cookie 读取权限。查询依赖 Gemini 网页使用的接口，格式可能变化。

1.4.4 支持[单页任务提醒](Tasks.md#桌面与网页)。在聊天页点击扩展后需额外确认。它只观察当前页面的控件和明确状态，向本机发送服务标识、随机编号、状态和可选的单次 Token 数。星轨只能通过随机编号请求激活仍在观察的标签页。再次点击可关闭。

**DeepSeek**　1.4.4 已移除开放平台网页读取和后台文档，不再申请 `platform.deepseek.com` 的站点权限。更新后需在 Chrome 重新加载扩展。原有[本机用量与历史账本](DeepSeek.md)由星轨主应用读取。`chat.deepseek.com` 仍支持主动开启当前聊天页的任务提醒。

连接其他服务的额度时，需要先在支持的 HTTPS 订阅页点击扩展图标。扩展只在选中的页面执行识别脚本，读取可见用量文字。遇到可见聊天输入框或会话标记时会跳过。成功后图标显示「OK」。同步时扩展只向主应用回传服务、周期、百分比、可选的额度计数及重置时间。关闭、刷新或导航离开页面后，需要在用量页重新点击扩展。这个步骤与 Gemini 的后台同步相互独立。

Chrome 通过 Native Messaging 启动 `GeminiLink`。它与主应用通过本机 Unix 套接字通信，传递查询指令、请求编号、额度、重置时间、规范化的会员名、临时账号比对标记和错误状态。扩展从 Gemini 用量页的当前账号字段生成加盐摘要，主应用在本机用 `agy login --status` 的结果进行比对。邮箱不经过扩展与主应用之间的通信，插件也不会将邮箱或 Gemini 临时摘要写入磁盘。任务标题与聊天内容不会传给扩展。扩展的定时器用于断线重连。

### 移除扩展与本机组件

只想暂停同步时，在 Chrome 扩展管理页停用此扩展即可。要完全移除扩展，请先在 Chrome 的扩展管理页移除「Agent Orbit · 用量同步」（旧名「Agent Orbit · Gemini 用量」），再用 Finder 的「前往文件夹」清理以下项目。

- `~/Library/Application Support/Agent Island/GeminiBridge`
- `~/Library/Application Support/Agent Island/GeminiLink`
- `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/local.clearlove.agentisland.gemini.json`

仅移除上述项目，保留 Chrome 的其他扩展和注册文件。

[扩展源码](../../Browser/GeminiBridge/) · [本机通信程序](../../Browser/Native/bridge.c) · [用量格式参考](https://github.com/lobner/gemini-usage/blob/main/README.md)
