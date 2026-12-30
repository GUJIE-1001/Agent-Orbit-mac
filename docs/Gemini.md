[← 返回 Agent Island](../README.md)

# Gemini 后台同步

开启后，Agent Island 在 Gemini 桌面任务开始、进行中和结束后查询额度。用量限额设置页和 Gemini 网页都可以关闭。**需要 Chrome 保持运行**，可以最小化浏览器。

如果只偶尔看一次用量，可以跳过扩展。开启 Agent Island 的「辅助功能 · 聊天状态和用量页」并完成 macOS 授权，打开 Gemini 桌面版的「设置 → 用量限额」即可同步。关闭该页后，面板保留上次有效读数，过期后自动失效。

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

3. 确认「Agent Island · Gemini 用量」已启用。只在一个 Chrome 个人资料里加载该目录。使用期间请保留这个文件夹。

### 3. 验证第一次同步

右键点刘海两侧，确认「Gemini 任务期间自动刷新 · Chrome」已开启。设置里的 Gemini 状态应显示「Chrome 已连接」。再打开工作台，选择 Gemini 主卡，点右上角刷新。读数旁出现「Chrome」与更新时间，表示已收到浏览器数据。这一步无需发送聊天消息。

## 什么时候会刷新

| 状态 | 行为 |
| --- | --- |
| 开始生成 | 识别到桌面任务后查询一次 |
| 任务进行中 | 通常每 8 秒一次，持续超过 10 分钟后每 30 秒，超过 30 分钟后每 2 分钟 |
| 任务结束 | 约 2 秒后再查询一次，短时间内多次结束会合并 |
| 没有任务 | 不会自动查询额度。需要更新其他设备产生的消耗时，可手动刷新 |
| 请求受限或失败 | 延后查询，服务端返回的重试时间优先 |

多个任务共用一次查询，相邻请求通常至少间隔 3 秒。显示的是**剩余比例**，重置时刻按 Mac 本地时区换算。服务端可能稍后才记入消耗。

## 连接排查

| 面板提示 | 检查方法 |
| --- | --- |
| 等待 Chrome 扩展连接 | 确认 Chrome 正在运行，扩展已启用，并且加载的是上述目录。点扩展卡片上的重新加载图标，再打开刘海设置。 |
| 检查 Gemini 登录 | 在安装扩展的 Chrome 个人资料中打开 Gemini，确认已登录并能查看用量。 |
| 核对 Chrome 账号 | 浏览器和桌面端的每周重置时间相差至少 3 分钟时，主应用会拒绝新读数。确认默认账号后，打开桌面端用量页重新同步。这个检查只能发现部分账号错配。 |
| 用量查询受限 | 等待冷却结束，避免反复点击刷新。 |
| 用量格式已变化 | 网页数据结构可能已变动。可暂时使用桌面端用量页同步。 |

## 权限与移除

扩展使用 Chrome 现有的登录状态访问 `gemini.google.com`，从 `www.gstatic.com` 读取网页查询所需的静态资源。它不申请浏览历史、标签页或 Cookie 读取权限，不向聊天页面注入脚本。查询依赖 Gemini 网页使用的接口，格式可能变化。

Chrome 通过 Native Messaging 启动 `GeminiLink`。它与主应用通过本机 Unix 套接字通信，传递查询指令、请求编号、额度、重置时间和错误状态。任务标题与聊天内容不会传给扩展。扩展的定时器用于断线重连。

### 移除扩展与本机组件

只想暂停同步时，在刘海设置中关闭自动刷新即可。要完全移除扩展，请先在 Chrome 的扩展管理页移除「Agent Island · Gemini 用量」，再用 Finder 的「前往文件夹」清理以下项目。

- `~/Library/Application Support/Agent Island/GeminiBridge`
- `~/Library/Application Support/Agent Island/GeminiLink`
- `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/local.clearlove.agentisland.gemini.json`

仅移除上述项目，保留 Chrome 的其他扩展和注册文件。

[扩展源码](../Browser/GeminiBridge/) · [本机通信程序](../Browser/Native/bridge.c) · [用量格式参考](https://github.com/lobner/gemini-usage/blob/main/README.md)
