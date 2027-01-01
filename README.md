<p align="center"><strong>English</strong> &nbsp;·&nbsp; <a href="README.zh-CN.md">简体中文</a></p>

<h1 align="center">Agent Orbit</h1>
<p align="center">
  Check your AI limits, track token usage, and see which tasks need you.<br>
  <sub>macOS 14 or later &nbsp;·&nbsp; Apple silicon &nbsp;·&nbsp; MIT</sub>
</p>

<p align="center">
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/Agent-Orbit-macOS-arm64.dmg"><strong>Download for Mac · 3.0.0</strong></a> &nbsp;·&nbsp;
  <a href="#install">Install</a> &nbsp;·&nbsp;
  <a href="docs/AgentCapabilities.md">Supported apps</a> &nbsp;·&nbsp;
  <a href="https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/tag/v3.0.0">Release notes</a>
</p>

![The notch opens to show ChatGPT, Gemini, and Claude quotas, reset times, and a seven-day usage trend. Sample data.](docs/images/v3/notch.jpg)

<p align="center"><sub>All previews use sample data. The models, organizations, and scores in the rankings preview are fictional.</sub></p>

## Four ways to keep an eye on your agents

**Notch.** Click the notch to see which limit resets next. Running tasks and open apps come first. If you have more than three services, swipe or scroll across the cards. Hover over the idle notch to see the apps you have open.

![Icons for running apps orbit the black hole in the idle notch.](docs/images/v3/orbit.jpg)

| Edge dock | Menu bar |
| --- | --- |
| ![Edge dock showing a quota ring for each open app and a ChatGPT detail panel. Sample data.](docs/images/v3/edge.jpg) | ![Menu bar showing the output rate above a compact usage summary. Sample data.](docs/images/v3/menu.jpg) |
| Click the ring to expand the dock. Hover over an icon for details or click it to switch apps. The bottom arrow opens an overview beside the dock. | Pick up to three metrics to keep in view. Click the black hole for today’s totals, or right-click it to open Settings. |

**Standalone window.** See recent tasks alongside today’s usage and your remaining quota. From any compact view, click the black hole in the panel to open the dashboard. Close it with **⌘W** to go back. To make the window your default, choose **Settings → Display mode → Window**.

![The standalone dashboard shows recent tasks, daily token totals, quota rings, and usage by service. Sample data.](docs/images/v3/window.jpg)

The edge dock, menu bar panel, and window use Liquid Glass on macOS 26 and a frosted background on macOS 14 and 15. All three respect Reduce Transparency.

## Find the days you used the most tokens

In the window, open **Token → 1 year → Heat**. Each column covers a week. Hover over a square to see the date and token count. Filter by service to investigate a spike, or switch to a line, bar, or skyline chart.

![A year of activity with a daily tooltip and an input cache hit rate. Sample data.](docs/images/v3/heatmap.jpg)

- **Cache hits** show the share of measured input tokens served from cache. Requests with no cache breakdown stay out of the calculation.
- **Live output** averages the last ten seconds of output. If a client reports only total usage, Orbit shows tokens consumed in the last minute. A task’s average includes input and time spent waiting.
- **Task alerts** let you return to an agent when it finishes, fails, asks for permission, or needs an answer. You approve requests in the original app. Open a task to see the counts its client recorded.

[How Orbit counts tokens](docs/LocalUsage.md) · [Task alerts and integrations](docs/Tasks.md)

## Compare models by task

Open **Rankings** to compare general capabilities with [Epoch AI’s ECI](https://epoch.ai/eci) or coding performance with [Arena](https://arena.ai/leaderboard/agent/code). Switch to the head-to-head results to see which answers people preferred. Explore web development, hard prompts, Chinese, math, and vision, or filter by model access and license.

![The rankings view compares fictional models and score intervals. No actual rankings are shown.](docs/images/v3/rankings.jpg)

Orbit checks for updates hourly while the page is open. Select a row to inspect its score range, or follow the source link to the original board. [How to read the rankings](docs/Rankings.md)

## Install

1. Quit any earlier version of Agent Island or Agent Orbit. [Download the disk image](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/Agent-Orbit-macOS-arm64.dmg), open it, and drag **Agent Orbit** into **Applications**.
2. Eject the disk image and launch Agent Orbit from Applications. Hover over the notch and click the black hole. On a Mac without a notch, reopen the app to bring up the panel.
3. Click **+** to manage services. To detect desktop controls and approval prompts, enable Agent Orbit in **System Settings → Privacy & Security → Accessibility**.

> [!IMPORTANT]
> The app and companion use ad hoc signatures. Apple hasn’t notarized either download. Verify the source and [SHA-256 checksums](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/SHA256SUMS.txt) before opening them. If macOS can’t verify the developer, review [Apple’s instructions](https://support.apple.com/en-us/102445). Stop if macOS reports damage or malware.

**Optional Chrome companion.** For Gemini background sync and supported web pages, [download version 1.4.4](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/Agent-Orbit-Gemini-macOS-arm64.zip) and follow the [Chrome setup guide](docs/Gemini.md). Local session history works without the extension.

<details>
<summary>Verify the download, troubleshoot an update, or uninstall</summary>

Save the disk image and checksum file in the same folder. From that folder, run

```sh
grep '  Agent-Orbit-macOS-arm64.dmg$' SHA256SUMS.txt | shasum -a 256 -c -
```

If you downloaded both packages, run `shasum -a 256 -c SHA256SUMS.txt`.

If desktop alerts stop after an update, remove the old Accessibility entry and add the copy in Applications. For stale Gemini numbers, check the Chrome profile and [sync status](docs/Gemini.md#troubleshooting).

To uninstall, quit Orbit in Settings, move the app to the Trash, and remove its Accessibility entry. If you installed the companion, [remove the extension and native host](docs/Gemini.md#uninstall).

</details>

## Supported services

Orbit shows the apps it detects, services you connect, and those with recorded usage. You can still look up past sessions after quitting an app.

| Service | Where to start |
| --- | --- |
| ChatGPT and Codex, Claude, Gemini and Antigravity | [Account limits](docs/Plans.md) and [local session history](docs/LocalUsage.md) |
| DeepSeek | [Harness history, API balance, statements, and the optional relay](docs/DeepSeek.md) |
| Grok, Kimi, MiniMax, Qwen, and Zhipu | [CLI logs, plan limits, and API balances](docs/Plans.md) |
| Doubao, Tencent, and Baidu Qianfan | [Supported clients and subscription pages](docs/ProviderComparison.md) |

A dash means the source didn’t provide a reading. Some chat totals are estimated from quota changes. Daily spending can also be estimated from a drop in balance. **[Check the feature matrix](docs/AgentCapabilities.md)** for details on each client, including what was tested on a Mac.

## Privacy and development

Orbit reads supported session logs on your Mac. You can disable individual services. It keeps usage counts and identifiers for deduplication. Some features also read task titles or window controls locally. Screen recording is unnecessary. Manually entered API keys go in macOS Keychain. The [optional DeepSeek relay](docs/DeepSeek.md) handles requests and credentials in memory and is off by default.

[Build and test](docs/Development.md) · [Data sources and credits](docs/ProviderComparison.md) · [MIT license](LICENSE) · [LobeHub icons](Assets/Lobe-LICENSE.txt) · [Zstandard](Vendor/zstd/LICENSE)

Agent Orbit is an independent project with no affiliation with the providers listed here.
