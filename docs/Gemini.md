[← Agent Orbit](../README.md)　·　**English** / [简体中文](zh-CN/Gemini.md)

# Set up Gemini background sync

[Download Chrome companion 1.4.4](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/Agent-Orbit-Gemini-macOS-arm64.zip) · [SHA-256 checksums](https://github.com/GUJIE-1001/Agent-Orbit-mac/releases/download/v3.0.0/SHA256SUMS.txt) · [Upgrade](#update-an-existing-installation)

The optional companion lets Orbit refresh Gemini limits while you work in the desktop app. You can close the Gemini website and its usage settings. **Keep Chrome running** in the background. The same extension supports [selected subscription pages](Plans.md#subscription-pages) and [chat alerts](Tasks.md#desktop-and-browser-alerts), which have their own permissions.

For an occasional reading, grant Orbit Accessibility access and open the usage limits page in Gemini’s desktop settings. Local logs, API balances, CLI checks, and statement imports work without Chrome.

## First installation

You’ll need [Agent Orbit](../README.md#install), macOS 14 or later on Apple silicon, and Google Chrome. Sign in to Gemini in the Chrome profile you plan to use. Its default Google account should match the desktop app.

1. Unzip the download and open **Agent Orbit Gemini.app**. Choose the install or update action, then copy the folder path. The installer places the files and registers a native messaging host for your macOS user. It needs no compiler or Python installation.
2. Open `chrome://extensions/`, turn on **Developer mode**, and click **Load unpacked**. Press **⌘⇧G**, paste the path below, press Return, and select the folder.

   ```text
   ~/Library/Application Support/Agent Island/GeminiBridge
   ```

3. Check that the Agent Orbit extension is enabled and shows **1.4.4**. Load it in only one profile. The folder still uses the original Agent Island name. Leave it in place.
4. Close the Gemini usage page. Click the refresh icon next to Gemini in Orbit and check the timestamp and remaining quota. You don’t have to send a message.

The installer and native host are ad hoc signed and lack Apple notarization. [Verify your download](../README.md#install) and review [Apple’s guidance](https://support.apple.com/en-us/102445) if macOS can’t verify the developer. See also [Chrome’s instructions for unpacked extensions](https://developer.chrome.com/docs/extensions/get-started/tutorial/hello-world#load-unpacked).

## Update an existing installation

Quit the old installer, unpack the new ZIP, run **Agent Orbit Gemini.app**, and choose the update action. Open `chrome://extensions/` and click **Reload** on the existing Agent Island or Agent Orbit card. Check the version and refresh Gemini once in Orbit.

Version 1.4.4 keeps the extension ID and messaging path and uses `activeTab` and `scripting`. The installer stops if it encounters a newer version, conflicting files, or a partial installation. Check the three paths under [Uninstall](#uninstall) before changing any files.

## Check your Ultra tier

If the card shows **Ultra ↗**, enable Accessibility and check your default Chrome account. Click the badge. Keep Google One in front until the current plan title appears, then reopen Overview. You can repeat this after a plan change.

Orbit briefly checks the current plan title in the frontmost Chrome window. It looks for 5× or 20×, then the associated Ultra storage amount in [Google’s plan information](https://support.google.com/googleone/answer/16476748?co=GENIE.Platform%3DDesktop&hl=en) (20 TB or 30 TB respectively). It ignores pricing, upgrades, and unrelated storage. An ambiguous title or hidden family plan leaves the badge at Ultra. A previous check applies only while the plan remains Ultra with the same weekly reset. This check can’t catch every profile mismatch.

## View Antigravity limits

Click the two-way arrow beside Gemini. This uses the [Antigravity CLI](https://antigravity.google/docs/cli/commands/usage/) independently of Chrome. If prompted, run `agy login` or `/Applications/Gemini.app/Contents/Helpers/agy login`, complete the Google sign-in, and refresh. Each service has its own percentage and reset time.

With companion 1.1.3 or later, matching Google accounts can share a plan label. Otherwise Orbit shows only a plan supplied by Antigravity, if available. After changing accounts, refresh Gemini first and Antigravity second.

Antigravity’s card counts today’s local Gemini model calls. A zero indicates usable history with no calls today. A dash indicates missing logs. The Gemini view and Token charts include all three Google sources.

## Refresh schedule

| State | When Orbit checks |
| --- | --- |
| A desktop task starts | Once on detection |
| Generation continues | Usually every 8 seconds, every 30 seconds after 10 minutes, then every 2 minutes after 30 minutes |
| Task ends | About 2 seconds later, combining nearby completions |
| Idle | No regular polling while collapsed. Reopening Overview or returning to Gemini can trigger a check if the account marker is missing or data is over 15 minutes old. Automatic catch-up checks are at least 15 minutes apart. |
| Rate limit or failure | Backs off and honors the server’s retry time |

Concurrent tasks share a query. Requests are usually at least three seconds apart. Orbit displays the remaining percentage and reset times in your Mac’s time zone. Usage may take time to appear upstream.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Waiting for Chrome | Keep Chrome running. Verify the extension directory, reload its card, and refresh in Orbit. |
| Sign-in required | Open Gemini in the same profile and check that usage is visible. |
| Account mismatch | A difference of three minutes or more between weekly reset times blocks the new reading. Check the default account and reopen the desktop usage page. |
| Rate limited | Wait for the cooldown before refreshing. |
| Unrecognized format | The web response may have changed. Use the desktop usage page for now. |

## Permissions and privacy

The extension uses your Chrome session on `gemini.google.com` and static resources from `www.gstatic.com`. It requests no browsing history, cookie-reading permission, or access to every website. Its timer reconnects the local bridge.

Chrome launches `GeminiLink` through Native Messaging. A local Unix socket carries commands, request IDs, limits, reset times, normalized plan names, errors, and a temporary salted account digest. Orbit compares the digest locally with `agy login --status`. The bridge never sends the email address to Orbit or saves the address or temporary digest. Orbit sends no task titles or chats to the extension.

For other services, click the extension on an eligible HTTPS subscription page. A successful connection shows **OK**. The extension skips chat interfaces and sends only the service, period, percentage, optional count, and reset time. Reconnect after navigation, reload, or closing the page.

Chat alerts require separate confirmation. The extension sends a service ID, random identifier, state, and optional per-task count. Orbit can focus a tab only while it’s being observed. [DeepSeek Platform billing access](DeepSeek.md#legacy-records) was removed in 1.4.4. Optional DeepSeek chat alerts remain available.

## Uninstall

Disable the extension in Chrome to pause sync. To remove it completely, first remove the Agent Orbit extension, then use **Go to Folder** in Finder to remove just these items.

- `~/Library/Application Support/Agent Island/GeminiBridge`
- `~/Library/Application Support/Agent Island/GeminiLink`
- `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/local.clearlove.agentisland.gemini.json`

[Extension](../Browser/GeminiBridge/) · [Native host](../Browser/Native/bridge.c) · [Usage format reference](https://github.com/lobner/gemini-usage/blob/main/README.md)
