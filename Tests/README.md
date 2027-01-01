[← Agent Orbit](../README.md) · [简体中文](#简体中文)

# Test suites

Run commands from the repository root. Start with fixtures and keep any captures made from real accounts out of Git.

| Command | What it covers |
| --- | --- |
| `bash test.sh` | [Usage](TokenTests.swift), [local history](LocalUsageTests.swift), [plans](PlanFetchTests.swift), [task matching](CodeTurnsTests.swift), [rankings](RankingTests.swift), and related readers |
| `bash verify.sh` | [AppKit interaction and rendering](PanelTests.swift), including display modes, charts, language changes, and alert states |
| `bash verify.sh --profile --workspace` | [Window navigation](Performance.swift) with synthetic tasks and usage |
| `bash Browser/test.sh` | [Usage parser](meter.mjs), [plans](plans.mjs), [chat events](turns.mjs), [worker](worker.mjs), [native messaging](native.py), and [installation](Installer.sh) |

See [build and test](../docs/Development.md) for additional flags, resource measurements, and which commands read live data.

## 简体中文

从仓库根目录执行测试。`bash test.sh` 检查本机记录与计量逻辑，`bash verify.sh` 验证原生界面，`bash Browser/test.sh` 验证 Chrome 组件。请勿提交真实账号的日志或截图。更多选项见[构建与测试](../docs/zh-CN/Development.md)。
