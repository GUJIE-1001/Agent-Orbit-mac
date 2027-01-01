[← Agent Orbit](../README.md) · [简体中文](#简体中文)

# Chrome companion

[Installation and troubleshooting](../docs/Gemini.md) · [Subscription pages](../docs/Plans.md#subscription-pages) · [Tab alerts](../docs/Tasks.md#desktop-and-browser-alerts)

The Mac app works without this component. Use it for Gemini background checks, a subscription page you connect, or task alerts on a chat tab you authorize.

| File | Role |
| --- | --- |
| [Manifest](GeminiBridge/manifest.json) | Extension identity, site access, and permissions |
| [Worker](GeminiBridge/worker.js) | Routes requests and manages connections |
| [Meter](GeminiBridge/meter.js) | Reads Gemini usage |
| [Plans](GeminiBridge/plans.js) | Parses limits on the selected subscription page |
| [Turns](GeminiBridge/turns.js) | Observes task state in a confirmed chat tab |
| [Native host](Native/bridge.c) | Connects Chrome Native Messaging to the local app |
| [Installer](Installer.swift) | Installs or updates files for the current macOS user |

From the repository root, run `bash Browser/build.sh` to package the companion and `bash Browser/test.sh` for isolated tests. [Build details](../docs/Development.md#chrome-companion)

## 简体中文

Chrome 组件可选。Gemini 后台查询、用户授权的订阅页和当前聊天页提醒各自独立。详见[安装与排查](../docs/zh-CN/Gemini.md)、[订阅页](../docs/zh-CN/Plans.md#订阅网页)、[任务提醒](../docs/zh-CN/Tasks.md#桌面与网页)及[构建与测试](../docs/zh-CN/Development.md#chrome-扩展与本机通信)。
