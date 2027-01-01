[← Agent Orbit](../README.md) · [简体中文](#简体中文)

# Service icons

The [Mac build](../build.sh) scales the selected PNGs to fit a 96-pixel square and bundles the [LobeHub license](Lobe-LICENSE.txt). It uses the white OpenAI mark on dark panels.

The black hole and orbital paths are project artwork. [Icon.swift](../Icon.swift) generates the app icon. [OrbitArt.swift](../OrbitArt.swift) renders the idle notch texture, and [IdleNotch](../Sources/IdleNotch.swift) adds the running clients at display time.

The [product previews](../docs/images/v3/) use simulated activity and stay outside the app bundle.

## 简体中文

[构建脚本](../build.sh)把选中的服务图标缩放至 96 像素以内，并随应用附上 [LobeHub 许可](Lobe-LICENSE.txt)。黑洞应用图标与待机星轨底图分别由 [Icon.swift](../Icon.swift) 和 [OrbitArt.swift](../OrbitArt.swift) 生成。运行中的服务图标由 [IdleNotch](../Sources/IdleNotch.swift) 动态加入。[模拟展示图](../docs/images/v3/)不打包进应用。
