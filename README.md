<p align="center"><strong>English</strong> &nbsp; / &nbsp; <a href="README.zh-CN.md">简体中文</a></p>

<h1 align="center">Agent Orbit</h1>
<p align="center">
  <strong>Five agents at work. One glance to see who needs you.</strong><br>
  Follow live output, handle requests and see where your tokens went, all from your Mac.
</p>
<p align="center">
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.2.0/Agent-Orbit-macOS-arm64.dmg"><img alt="Download Agent Orbit for Mac" src="https://img.shields.io/badge/Download_for_Mac-v3.2.0-1c747b?style=for-the-badge&amp;logo=apple&amp;logoColor=white"></a>
</p>
<p align="center"><sub>macOS 14+ &nbsp; · &nbsp; Apple silicon &nbsp; · &nbsp; Swift / AppKit / Metal &nbsp; · &nbsp; Build 38</sub></p>

<p align="center">
  <a href="#install">Install &amp; upgrade</a> &nbsp; · &nbsp;
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/tag/v3.2.0">Release notes</a> &nbsp; · &nbsp;
  <a href="docs/AgentCapabilities.md">19 integrations</a> &nbsp; · &nbsp;
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.2.0/SHA256SUMS.txt">SHA-256</a>
</p>

![Pulse Galaxy showing five synthetic agents around a central star in the Mac app](docs/images/v3.2/galaxy-en.jpg)

<p align="center"><sub>Pulse Galaxy · Five simulated clients. All previews use sample data.</sub></p>

## When one agent needs you

Codex is running tests. Gemini is still writing. Claude needs permission to run a command. Open **Pulse Galaxy** below **Recap**, then expand it to full screen. Each agent has its own point of light. Follow the branch to the request.

| 🔴 Permission | 🟡 Question |
| :---: | :---: |
| ![Red permission branch reaching out from Claude](docs/images/v3.2/galaxy-approval.jpg) | ![Yellow question branch beside DeepSeek](docs/images/v3.2/galaxy-question.jpg) |
| Review the action and choose **Allow** or **Deny**. | Pick a suggested answer or type a reply. |

A **green pulse** means work is ready to review. Click it to return to the client. A **red and yellow** link signals a failure or an exhausted quota. Press **Esc** to return to the window, where alerts appear in the notch.

Orbit only offers in-place controls for requests it can verify, including opt-in [CLI hooks](docs/Tasks.md). Each decision requires your click. If a client exposes no safe control, return to its window.

## Follow the work from a session to a project

| **01　Check your limits** | **02　See what ran together** |
| :--- | :--- |
| ![Quota windows, output rate and recent tasks](docs/images/v3.2/glass-en-overview.jpg) | ![Overlapping agent sessions over 24 hours](docs/images/v3.2/light-en-parallel.jpg) |
| See the next reset, recent output in `tok/s` and active tasks. Open a session for a closer look. | Compare **24 hours** or **7 days**. Shaded bands reveal when agents worked in parallel. |
| **03　Find your busiest project** | **04　Compare API prices and plans** |
| ![Projects ranked by token usage](docs/images/v3.2/glass-en-projects.jpg) | ![Monthly API price comparison and shared Google plan](docs/images/v3.2/warm-en-value.jpg) |
| Sessions with the same verified project root count together across tools. Unassigned usage stays visible. | Switch between this week, this month, this year and all time. Gemini and Antigravity keep separate quotas and share one plan fee. |

**Reading the numbers.** The API price is a comparison calculated from recorded tokens. Model matching, fallback rates and plan overrides can affect it. Use your provider’s invoice for actual charges. A missing reading stays blank. [How usage is counted](docs/LocalUsage.md) · [Connect a plan](docs/Plans.md)

## A recap worth sharing

Pick **7 days**, **30 days**, **the past year** or **all time**. Find your busiest day, most-used model, leading project and longest streak. Choose one of **13 illustrated covers** or a chart, then copy or save a PNG. A cover and your local avatar can be different.

<p align="center">
  <img width="24%" src="docs/images/v3.2/poster-gpt-en.jpg" alt="GPT annual recap with sample metrics">
  <img width="24%" src="docs/images/v3.2/poster-claude-en.jpg" alt="Claude annual recap with sample metrics">
  <img width="24%" src="docs/images/v3.2/poster-deepseek-en.jpg" alt="DeepSeek annual recap with sample metrics">
  <img width="24%" src="docs/images/v3.2/poster-glm-en.jpg" alt="GLM annual recap with sample metrics">
</p>

<details>
<summary><strong>See the recap editor and what stays private</strong></summary>

![Recap editor with a cover picker and personal highlights](docs/images/v3.2/dark-en-recap.jpg)

The illustrated export is 1080 × 1920. Pick which optional metrics to show and review the preview before sharing. Your local nickname stays off the card. Git activity uses local history and GitHub remote-tracking branches. It can miss unfetched work. The count refers to commits. Multiple commits can travel in a single push.

</details>

## Five ways to keep Orbit nearby

| Notch | Menu bar | Edge Dock | Floating Orb |
| :---: | :---: | :---: | :---: |
| ![Notch panel](docs/images/v3.1/notch.jpg) | ![Menu bar panel](docs/images/v3.1/menu-compact.jpg) | ![Edge Dock](docs/images/v3.1/edge-dock.jpg) | ![Floating Orb](docs/images/v3.1/orb-active.jpg) |
| Check limits between tasks. | Peek at the day’s activity. | Pin the panel to the edge. | Drag it beside your editor. |

Open the **standalone window** for the full dashboard, [model rankings](docs/Rankings.md) and [usage charts](docs/images/v3.1/skyline-glass.jpg). Choose Glass, Light, Dark or Warm in Settings. Each compact view has a shortcut to full-screen Pulse Galaxy. Compact previews above show version 3.1.

## Supported tools & boundaries

**19 integrations** · ChatGPT / Codex, Claude, Gemini, Antigravity, DeepSeek, Grok, Kimi, MiniMax, Qwen, GLM, Doubao, Tencent TokenHub / CodeBuddy, WorkBuddy, Baidu Qianfan, Hermes, OpenClaw, OpenCode, Cursor and GitHub Copilot.

A service may expose a balance without providing session history. Check the [capability matrix](docs/AgentCapabilities.md) for each client’s quota, output, context and task support. The [source guide](docs/ProviderComparison.md) distinguishes live checks from fixtures.

- **Local by default.** History and your profile live on this Mac. Manually entered API keys use Keychain. The original bundle ID, `local.clearlove.AgentIsland`, preserves the storage location across upgrades.
- **Optional connections.** Provider refreshes and rankings can use the network. The [Chrome companion](docs/Gemini.md) supports selected pages. The [DeepSeek relay](docs/DeepSeek.md) is off by default. Orbit does not copy browser cookies or open hidden collection tabs.

<a id="install"></a>
## Install & upgrade

1. On an **Apple silicon Mac running macOS 14 or later**, download the [Mac disk image](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.2.0/Agent-Orbit-macOS-arm64.dmg) and [SHA256SUMS.txt](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.2.0/SHA256SUMS.txt). Verify the file before opening it.
2. Quit Agent Orbit or Agent Island. Open the DMG, drag **Agent Orbit** to **Applications**, and replace the old app. Keep existing preferences and caches. Eject the disk image, then launch the app from Applications.
3. On first launch, pick an avatar and a local nickname. Click **Manage services** to connect tools. Enable **System Settings → Privacy & Security → Accessibility** if you want supported desktop controls.
4. For supported Gemini refreshes and subscription pages, optionally install the [Chrome companion 1.4.4](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.2.0/Agent-Orbit-Gemini-macOS-arm64.zip) using the [setup guide](docs/Gemini.md). Local session tracking works independently.

> [!IMPORTANT]
> This release is ad hoc signed and has no Apple notarization. If macOS blocks launch, review [Apple’s guidance](https://support.apple.com/en-us/102445). If desktop alerts stop after an upgrade, re-add the app in Accessibility.

<details>
<summary><strong>Verify the download and build from source</strong></summary>

Run the first command in the folder containing the DMG and checksum file. For a source build, run the remaining commands from the repository root with Apple Command Line Tools installed.

```sh
grep '  Agent-Orbit-macOS-arm64.dmg$' SHA256SUMS.txt | shasum -a 256 -c -

bash test.sh
bash verify.sh
bash build.sh
```

The build produces `build/Agent-Orbit.zip`. [Development guide](docs/Development.md) · [Task integration](docs/Tasks.md)

To uninstall, quit Orbit, move the app to Trash and remove its Accessibility entry. Follow the [companion removal steps](docs/Gemini.md#uninstall) if you installed it.

</details>

## Repository & file guide

| Area | Start here |
| --- | --- |
| App lifecycle and five display modes | [Controller](Sources/Controller.swift) · [Presentation](Sources/Presentation.swift) · [Window](Sources/Workspace.swift) |
| Live scene and alerts | [Pulse stage](Sources/PulseStage.swift) · [Rendering](Sources/PulseScene.swift) · [Approvals](Sources/ApprovalInbox.swift) · [CLI](Tools/orbit-task.swift) |
| Usage, projects and subscriptions | [Index](Sources/Tokens.swift) · [Usage review](Sources/UsageReview.swift) · [Price comparison](Sources/ModelPricing.swift) |
| Shareable reports | [Recap](Sources/Recap.swift) · [Local Git](Sources/RecapGit.swift) · [Poster layout](Sources/RecapPoster.swift) |
| Build and verify | [Tests](Tests/) · [Browser companion](Browser/) · [Source map](docs/Development.md) · [Sample captures](docs/images/v3.2/) |

## Credits & license

[MIT license](LICENSE) · [LobeHub service icons](Assets/Lobe-LICENSE.txt) · [Zstandard](Vendor/zstd/LICENSE) · [Illustrations and references, including ZipZipPipe](Assets/Recap/Credits.txt)

Inspired in part by [token-monitor](https://github.com/Javis603/token-monitor). Agent Orbit is independent and unaffiliated with the listed providers.
