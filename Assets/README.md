[← Agent Orbit](../README.md) · [简体中文](#简体中文)

# Service icons

The [Mac build](../build.sh) scales the 19 official service PNGs to fit a 96-pixel square and bundles the [LobeHub license](Lobe-LICENSE.txt). Monochrome marks automatically render as white on dark/glass surfaces and dark ink (`#0F172A`) on Light and Warm surfaces.

The black hole and orbital paths are project artwork. [Icon.swift](../Icon.swift) generates the app icon. [OrbitArt.swift](../OrbitArt.swift) renders the idle notch texture, and [IdleNotch](../Sources/IdleNotch.swift) adds the running clients at display time.

The [product previews](../docs/images/v3.1/) use simulated activity and stay outside the app bundle.

## 简体中文

[构建脚本](../build.sh)把 19 款服务官方图标缩放至 96 像素以内，并随应用附上 [LobeHub 许可](Lobe-LICENSE.txt)；单色图标在深色/液态玻璃下显示白色，在浅色/暖色模式下自动着色为深墨色。黑洞应用图标与待机星轨底图分别由 [Icon.swift](../Icon.swift) 和 [OrbitArt.swift](../OrbitArt.swift) 生成。运行中的服务图标由 [IdleNotch](../Sources/IdleNotch.swift) 动态加入。[模拟展示图](../docs/images/v3.1/)不打包进应用。

[Profile avatars · 头像](Avatars/) · [Recap covers · 战报封面](Recap/) · [Illustration credits · 插画署名](Recap/Credits.txt)
