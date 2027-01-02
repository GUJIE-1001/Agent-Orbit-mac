[← Agent Orbit](../README.md) · [简体中文](#简体中文)

# Mac app source guide

Start with [main.swift](main.swift) and [Controller.swift](Controller.swift). The controller coordinates the panel, active clients, and alert queue. [Presentation.swift](Presentation.swift) owns the five display modes (Notch, Floating Orb, Edge Dock, Menu Bar, Standalone Window) and temporary dashboard window.

| If you’re working on… | Start here |
| --- | --- |
| Notch, Floating Orb, and Edge Dock | [Idle animation](IdleNotch.swift), [Floating Orb](FloatingOrb.swift), [panel drawing](IslandView.swift), [edge geometry](EdgeDock.swift), [service summaries](EdgeSummary.swift) |
| Standalone window & themes | [Workspace](Workspace.swift), [overview](WorkspaceHome.swift), [service details](WorkspaceDetail.swift), [glass & themes](OrbitGlass.swift), [theme glyphs](OrbitGlyph.swift) |
| Service visibility | [Discovery](ServiceInventory.swift), [ordering](ServiceList.swift), [scrolling](ServiceStrip.swift), [multi-display visibility](WindowVisibility.swift) |
| Usage and charts | [Token index](Tokens.swift), [local readers](LocalUsage.swift), [multi-client parsers](LocalUsageRecords.swift), [charts & crystal skyline](Chart.swift), [styles](UsageStyle.swift), [live rates](OutputRate.swift) |
| Alerts & in-place controls | [Approval matching](Permission.swift), [overlay alerts](SignalUI.swift), [events](ProviderCompletion.swift), [CLI hook port](TaskPort.swift), [recent tasks](ProviderJournal.swift), [details](TaskDetail.swift) |
| Model comparisons | [Source validation and caching](RankingStore.swift), [ranking view](RankingView.swift) |

See the [full source map](../docs/Development.md#source-map) and [coverage by client](../docs/AgentCapabilities.md) before changing an integration.

## 简体中文

从 [main.swift](main.swift) 和 [Controller.swift](Controller.swift) 查看应用入口与面板状态。[Presentation.swift](Presentation.swift) 管理五种形态（刘海、悬浮球、边缘停靠、菜单栏、独立窗口）和临时主窗，[OrbitGlass.swift](OrbitGlass.swift) 管理四层液态玻璃与全局四套主题。其他模块见[源码目录](../docs/zh-CN/Development.md#目录)与[客户端支持表](../docs/zh-CN/AgentCapabilities.md)。
