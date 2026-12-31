[← 返回 Agent Orbit](../README.md)

# Gemini 后台同步

开启后，Agent Orbit 在 Gemini 桌面任务开始、进行中和结束后查询额度。用量限额设置页和 Gemini 网页都可以关闭。**需要 Chrome 保持运行**，可以最小化浏览器。

如果只偶尔看一次用量，可以跳过扩展。在 macOS「系统设置 → 隐私与安全性 → 辅助功能」中允许 Agent Orbit，打开 Gemini 桌面版的「设置 → 用量限额」即可同步。关闭该页后，面板保留上次有效读数，过期后自动失效。

## 初次安装

先按[快速安装](../README.md#快速安装)构建并打开主应用。在需要同步的 Chrome 个人资料中登录 Gemini，确认默认 Google 账号与桌面版一致。

### 1. 放置本机组件

在仓库根目录依次运行以下命令。需要 Apple 命令行工具和 Python 3，无需管理员权限。

```bash
bash Browser/build.sh
/usr/bin/python3 Browser/install.py
```

脚本会构建 `GeminiLink`，放置扩展文件并向当前用户的 Chrome 注册本机通信程序。如果提示 `Files already exist. No changes.`，说明目标位置已有文件，脚本没有覆盖它们。若之前已成功安装，可直接检查扩展状态。

### 2. 在 Chrome 加载扩展

1. 在 Chrome 地址栏输入 `chrome://extensions/`，开启右上角的「开发者模式」。
2. 点「加载已解压的扩展程序」。在文件选择器中按 **⌘⇧G**，输入下面的目录，回车确认，再点「选择」。

   ```text
   ~/Library/Application Support/Agent Island/GeminiBridge
   ```

3. 确认「Agent Orbit · Gemini 用量」已启用。只在一个 Chrome 个人资料里加载该目录。使用期间请保留这个文件夹。

### 3. 验证第一次同步

关闭 Gemini 桌面用量页，在 Agent Orbit 概览中点 Gemini 旁的刷新图标，检查更新时间和额度。面板只显示更新时间。用同一账号核对读数即可，无需发送聊天消息。

## 从旧版扩展更新

扩展 1.1.2 更新为 Agent Orbit 名称，沿用扩展 ID、原有权限和本机通信路径。1.1.1 仍可使用。旧版用户可从新版仓库根目录更新以下三个文件。

```bash
cp Browser/GeminiBridge/manifest.json Browser/GeminiBridge/meter.js Browser/GeminiBridge/worker.js "$HOME/Library/Application Support/Agent Island/GeminiBridge/"
```

在 `chrome://extensions/` 重新加载「Agent Island · Gemini 用量」，显示名称会变为「Agent Orbit · Gemini 用量」，随后在概览刷新 Gemini 一次。

## 核对 Ultra 档位

Gemini 已返回具体档位时无需操作。只显示「Ultra ↗」时，请先确认已为 Agent Orbit 开启辅助功能，Chrome 当前个人资料的默认 Google 账号与 Gemini 一致。点会员标识后，保持 Google One 的方案页位于前台，等「当前计划」加载完成，再打开概览。切换档位后可再次点标识核对。

插件只在点按后短暂检查前台 Chrome 的 Google One 方案页，读取当前计划标题。优先看 5× 或 20×，也可使用标题中与 Ultra 一同出现的套餐容量。[Google 的方案说明](https://support.google.com/googleone/answer/16476748?co=GENIE.Platform%3DDesktop&hl=zh-hant)列出 5× 对应 20 TB、20× 对应 30 TB。忽略定价、升级选项和其他存储空间。没有明确标题、信息冲突或家庭成员看不到方案时，保留 Ultra。仅在每周重置时间相同且套餐仍为 Ultra 时复用确认结果。Google One 的核对只读取套餐标题，无法排除不同 Chrome 个人资料之间的所有错配。

## 查看 Antigravity 额度

在概览点 Gemini 旁的双向箭头。该视图使用 [Antigravity CLI 的用量命令](https://antigravity.google/docs/cli/commands/usage/)，无需 Chrome 扩展。若提示登录，可在终端运行 `agy login`。使用 Gemini 自带命令行工具时可运行 `/Applications/Gemini.app/Contents/Helpers/agy login`。按 Google 提示完成登录，再刷新该栏。两个服务的剩余比例和重置时刻分别读取。

- 安装扩展 1.1.2 后，若 Gemini 和 Antigravity CLI 登录同一 Google 账号，两个视图显示同一会员名。账号不同、未登录或无法核对时，只显示 Antigravity 自己提供的会员名，缺失则隐藏标识。切换账号后先刷新 Gemini，再切到 Antigravity 刷新一次。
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

扩展使用 Chrome 现有的登录状态访问 `gemini.google.com`，从 `www.gstatic.com` 读取网页查询所需的静态资源。它不申请浏览历史、标签页或 Cookie 读取权限，不向聊天页面注入脚本。查询依赖 Gemini 网页使用的接口，格式可能变化。

Chrome 通过 Native Messaging 启动 `GeminiLink`。它与主应用通过本机 Unix 套接字通信，传递查询指令、请求编号、额度、重置时间、规范化的会员名、临时账号比对标记和错误状态。扩展从 Gemini 用量页的当前账号字段生成加盐摘要，主应用在本机用 `agy login --status` 的结果进行比对。邮箱不经过扩展与主应用之间的通信，插件也不会将邮箱或摘要写入磁盘。任务标题与聊天内容不会传给扩展。扩展的定时器用于断线重连。

### 移除扩展与本机组件

只想暂停同步时，在 Chrome 扩展管理页停用此扩展即可。要完全移除扩展，请先在 Chrome 的扩展管理页移除「Agent Orbit · Gemini 用量」，再用 Finder 的「前往文件夹」清理以下项目。

- `~/Library/Application Support/Agent Island/GeminiBridge`
- `~/Library/Application Support/Agent Island/GeminiLink`
- `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/local.clearlove.agentisland.gemini.json`

仅移除上述项目，保留 Chrome 的其他扩展和注册文件。

[扩展源码](../Browser/GeminiBridge/) · [本机通信程序](../Browser/Native/bridge.c) · [用量格式参考](https://github.com/lobner/gemini-usage/blob/main/README.md)
