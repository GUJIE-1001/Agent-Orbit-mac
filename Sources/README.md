[← Agent Orbit](../README.md) · [简体中文](#简体中文)

# Mac app source guide

Start with [main.swift](main.swift) and [Controller.swift](Controller.swift). The controller coordinates the panel, active clients, and alert queue. [Presentation.swift](Presentation.swift) owns the display mode and temporary dashboard window.

| If you’re working on… | Start here |
| --- | --- |
| The notch and edge dock | [Idle animation](IdleNotch.swift), [panel drawing](IslandView.swift), [edge geometry](EdgeDock.swift), [service summaries](EdgeSummary.swift) |
| The standalone window | [Workspace](Workspace.swift), [overview](WorkspaceHome.swift), [service details](WorkspaceDetail.swift), [glass](OrbitGlass.swift) |
| Service visibility | [Discovery](ServiceInventory.swift), [ordering](ServiceList.swift), [scrolling](ServiceStrip.swift) |
| Usage and charts | [Token index](Tokens.swift), [local readers](LocalUsage.swift), [chart](Chart.swift), [styles](UsageStyle.swift), [live rates](OutputRate.swift) |
| Alerts | [Approval matching](Permission.swift), [events](ProviderCompletion.swift), [recent tasks](ProviderJournal.swift), [details](TaskDetail.swift) |
| Model comparisons | [Source validation and caching](RankingStore.swift), [ranking view](RankingView.swift) |

See the [full source map](../docs/Development.md#source-map) and [coverage by client](../docs/AgentCapabilities.md) before changing an integration.

## 简体中文

从 [main.swift](main.swift) 和 [Controller.swift](Controller.swift) 查看应用入口与面板状态。[Presentation.swift](Presentation.swift) 管理四种形态和临时主窗。其他模块见[源码目录](../docs/zh-CN/Development.md#目录)与[客户端支持表](../docs/zh-CN/AgentCapabilities.md)。
