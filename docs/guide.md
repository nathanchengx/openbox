# Open Box guide

[Quick start](../README.md#on-your-mac) · [Troubleshooting](#troubleshooting) · [Build and test](#build-and-test)

## Install on your Mac

Download the [signed and notarized disk image](https://github.com/nathanchengx/openbox/releases/download/v0.1.14/Open-Box.dmg) for macOS 14 or later on Apple silicon or Intel. Quit any older Driver from the menu bar, open the DMG, drag Open Box Driver to Applications and launch that copy. You can eject the disk image. Your phone only needs a browser.

## Choose a mode

Choose an **Agent** in Open Box Driver before sharing.

| Agent | Setup on the Mac |
| --- | --- |
| Codex (preselected) | Install [Codex CLI](https://developers.openai.com/codex/cli/), run `codex` in Terminal and sign in with your subscription account. |
| Claude Code | Install [Claude Code](https://code.claude.com/docs/en/overview), run `claude` in Terminal and sign in with your subscription account. |
| Codex + Ollama | Install [Codex CLI](https://github.com/openai/codex) and start [Ollama](https://github.com/ollama/ollama). Choose a downloaded model that supports tools. No hosted AI plan is required. |
| Desktop only | No agent needed. This mode hides chat and disables agent launches. |

Open Box checks standard CLI locations first, then looks for bundled tools in ChatGPT, Codex and Claude installations. Detection does not verify sign-in. If both Codex and Claude Code are installed, you can switch between them in the browser when using either as the default. The Mac handles sign-in. Your provider’s usage limits and charges apply.

For local inference, Open Box lists models from Ollama on port 11434 and starts Codex with `--oss --local-provider ollama --model <name>`. Tool and screenshot support depends on the model. If you stop Ollama or remove the model, the task can fail. Open Box never switches to a paid agent automatically. Tools may still access the internet.

## Pair safely

Use a trusted private network. Both devices need the same local IPv4 subnet. Avoid public Wi-Fi and never forward port 9437 to the internet.

1. Click **Allow** next to **Screen sharing** and grant macOS Screen Recording access to Open Box Driver. Reopen the app if prompted.
2. To let your agent click and type in Mac apps, allow **Mouse and keyboard** and grant Accessibility. You can also do this during a session before starting a new task.
3. **Local network** is a permission in Open Box Driver. It defaults to **This Mac only**. To pair a phone or laptop, click **Allow**. If the Mac has multiple addresses or uses a shared address range, choose a trusted address when prompted.
4. Click **Start sharing** to get a pairing code. With **Local network** on, the Driver uses Bonjour to advertise `obox.local` on the selected network. macOS may ask for Local Network access. You don’t need to rename the Mac or set anything up. The browser connects directly without a cloud redirect.
5. Click **Copy** and paste the displayed address into your browser. Use `https://obox.local:9437` only if the Driver shows it. You can also enter the numeric address or scan the QR code, which contains only that address. **This Mac only** uses `https://localhost:9437` on the Mac and has no QR code.
6. Open Box uses a self-signed certificate. Before accepting a warning or entering the code, compare the certificate’s SHA-256 fingerprint in your browser with **Check certificate** in the Driver. Stop if you can’t verify a match. A network change can regenerate the certificate.
7. Enter the six-digit code from the Mac and select **Connect**. Keep the code private. It expires after five minutes or five failed attempts.
8. Compare the four digits in the browser and the Driver. Click **Approve** on the Mac within 60 seconds only if they match. If you deny, cancel or miss the deadline, start over with a fresh code.

Open Box creates `~/Library/Application Support/Obox/Workspace` automatically. Agents start there and run as your macOS user. Open Box doesn’t sandbox agents. Depending on the CLI’s permissions, they may access other files even with **Mouse and keyboard** off. Consider a dedicated Mac or standard user account.

The paired browser can see your main display. Your AI provider may receive prompts, file contents and screenshots.

## Ask your Mac

After pairing, type what you want in the browser. In the [Finder demo](https://obox.dev/#demo), “Find my Big Sur posters” brings up three files in Downloads. “Open the one with the bridge” opens the matching PDF in Preview. Try it with a folder on your Mac. Keep the same agent selected for follow-up questions. Codex and Claude Code each have their own conversation.

Obox treats messages as requests to act on the Mac. “Show me the poster” asks Obox to open it in Preview. Obox can also show local images and PDFs from the current task in Preview if the provider returns just a file link. Other kinds of work use the relevant Mac app.

Send up to 20 more messages while Obox is working. They run one at a time in order. Remove a waiting message with ×. Stop cancels the current task and clears the queue. Disconnecting or locking the Mac clears it too. A message sent with control off stays that way even if you enable control later.

Chat works without **Mouse and keyboard**. Enable it before sending a request that needs the agent to see the screen, click or type in an app through Open Box.

## Use the desktop

Keep the Mac awake and unlocked with an active display. The Driver window hides after pairing. Reopening it keeps the desktop and chat live. The Driver itself stays out of the video, and remote mouse and keyboard input is disabled while its settings are visible. Use **Stop sharing** to disconnect.

**Mouse and keyboard** starts off. Click **Allow** in the Driver and grant Accessibility. Grant access within two minutes. When you first grant Accessibility during setup, the Driver reopens and checks access before showing a neon-green **Allowed** badge. If you are sharing already and access takes effect immediately, the session stays connected. If permission is still pending, choose **Restart Driver** and pair again. After cancellation or timeout, click **Allow** to try again. Hide Driver settings to enable remote input. Send a new task in chat. Try “Open obox.dev in Chrome, then switch to Finder.” Codex and Claude Code can use Open Box to open Mac apps by name, open HTTPS links in Google Chrome, inspect the main display, move the pointer, drag, scroll, click, type and press keyboard shortcuts. macOS may require you to handle protected prompts yourself.

The Driver makes these tools available for the task when you start it with control enabled and settings hidden. Open Box permits the agent to use them without asking you to approve each action. Opening settings pauses desktop input. Turning control off or stopping the task revokes the tools. A task started without control needs to be sent again after you enable it.

Use the cursor icon next to **Expand desktop** to toggle **Show cursor and clicks**. The orange pointer follows the Mac’s main display. Rings mark clicks made through Open Box. Actions that don’t use the mouse, such as file edits, produce no rings. The browser remembers your display preference.

Open Box sends compressed snapshots of the main display a few times per second. It has no audio, video stream or virtual display.

### Step in yourself

With **Mouse and keyboard** enabled, select **Take control** in the browser. If the agent is working, confirm that you want to stop the task first. Click, double-click, scroll or type. On a touchscreen, long-press for a right-click and swipe to scroll. Choose **Release control** to chat again. To revoke browser and agent control immediately, right-click the Open Box menu bar icon and choose **Disable Mouse and Keyboard**.

## End a session

Only one browser can pair at a time. It must keep the same IP address. To reconnect, use the exact address you paired with. If the Mac loses the Bonjour name, sessions using that name end. Sessions using the numeric address can continue. Sessions end after eight hours or 15 minutes without authenticated requests. The browser’s automatic checks for updates count as activity. If the Mac locks, sleeps or loses its selected network address, you’ll need to pair again.

**Disconnect** in the browser or **Stop sharing** on the Mac ends pairing, clears the chat, stops the current task and turns off **Mouse and keyboard**. The Driver closes the listener and resets **Local network** to **This Mac only**. Right-click the Open Box menu bar icon to disable Mouse and Keyboard or Local Network. Disabling the network while sharing also ends the session.

Right-click Box Buddy in the Mac menu bar to choose **Open at Login** or quit the app. Opening at login leaves sharing off.

Closing a tab leaves the task running. Reopen the same address in the same browser to resume while the session cookie is valid. Only one task runs at a time. Replies appear when the task finishes. Tasks time out after 30 minutes. Commands that require interactive approval may be denied.

Open Box keeps the latest 40 messages in memory and resumes a separate conversation per provider. Clearing chat forgets the conversation IDs in Open Box. Existing files, completed actions and the agent’s own history remain.

## Troubleshooting

| Problem | Try this |
| --- | --- |
| No QR code | **This Mac only** is the default. Connect to Wi-Fi or Ethernet, stop sharing, allow **Local network** in the Driver and click **Start sharing** again. |
| `obox.local` is missing or won’t open | Another Mac may already use the name, or the network may block Bonjour. Scan the QR code or open the numeric HTTPS address shown in the Driver. Verify the fingerprint before entering the code. |
| Browser cannot reach the Mac | Check the current address and subnet. Guest Wi-Fi often blocks connections between devices. Check that the macOS firewall permits incoming connections for Open Box Driver. |
| Pairing expired, canceled or denied | If sharing is still active, click **Stop sharing**. Allow **Local network** for other devices and click **Start sharing** to get a fresh code. |
| No agent or no reply | Run the command in Terminal on the Mac and verify sign-in. Open Box checks common Homebrew, npm and user bin directories plus its launch PATH. Finder may have a different PATH from Terminal. |
| No pairing code | Grant Screen Recording to Open Box Driver in System Settings → Privacy & Security. Reopen the app if prompted and click **Start sharing** again. |
| Blank desktop or missing chat | Check for an active display. After sleep or lock, unlock the Mac and pair again. |
| Agent cannot click or type | Check **Mouse and keyboard** in the Driver and Accessibility on the Mac. Wait for the green **Allowed** badge and hide Driver settings before sending a new task. If access is still pending, click **Restart Driver** and pair again. macOS or the agent may block some actions. |
| Sharing fails to start | Check that port 9437 is free. After changing networks, allow **Local network** again before restarting sharing. |

When reporting a problem, omit pairing codes, approval digits, cookies, private keys, screenshots of personal content, prompts and credentials.

## Build and test

Install Xcode Command Line Tools with `xcode-select --install` if needed. Use a current macOS SDK and Swift 5.10 or later. Download the [source archive](https://github.com/nathanchengx/openbox/archive/refs/tags/v0.1.14.zip), unzip it and double-click **Build Open Box.command** to compile and launch the app. Or run the following in Terminal.

```sh
git clone https://github.com/nathanchengx/openbox.git
cd openbox
swift test
./scripts/build.sh --dmg
open "dist/Open Box Driver.app"
```

Tests use temporary directories, simulated agents and a loopback HTTPS server. They need no AI accounts or active screen capture. The browser uses plain HTML, CSS and JavaScript with no npm install.

For a universal image with a compatible Xcode toolchain, run `OBOX_UNIVERSAL=1 ./scripts/build.sh --dmg`. The image and checksum appear in `dist/`. To verify a download, place both files together and run `shasum -a 256 -c Open-Box.dmg.sha256` in that directory. See the [release guide](releasing.md) for Developer ID signing and Apple notarization.

### Test with two devices

1. Show only test content on the Mac. Allow **Local network**, leave **Mouse and keyboard** off and start sharing. Use **Copy** and check that the address matches the Driver. Verify the certificate before entering the six digits. Cancel once. Allow **Local network** again, restart sharing, scan the QR code and verify the numeric address and certificate before entering the fresh code. Check the four digits and approve on the Mac. Confirm a second browser cannot reuse the code.
2. Ask the default agent to draft a short itinerary. Refresh the tab, check the conversation, stop a task and switch providers if both are installed.
3. Open a blank document on the Mac. Enable **Mouse and keyboard**, grant Accessibility, close the Driver window, take control, type sample text and release control.
4. With only test content visible, ask the agent to click in the document and type. Verify the cursor and ring, toggle them off and back on, and check the expanded view. This may send the display to the provider and consume plan usage.
5. Confirm that the live desktop updates with the Driver hidden. Reopen the Driver window and confirm the desktop stays live, chat accepts new tasks and remote input is blocked. Right-click the Open Box menu bar icon, choose **Disable Mouse and Keyboard**, close the window and verify the browser can only view the desktop. Lock and unlock the Mac and verify the session ended.
6. Start sharing again if needed and pair the phone. Stop sharing and confirm **This Mac only** is restored. Allow **Local network** again, restart sharing and verify the old session cookie fails.

## Source layout

Under [Sources/OboxDriver](../Sources/OboxDriver) you’ll find the following components.

- `Driver.swift` and `DriverView.swift` manage the menu bar app and sharing controls.
- `LocalAlias.swift` advertises `obox.local` through Bonjour on the selected network while sharing.
- `NetworkIdentity.swift` generates a per-Mac TLS identity with the system OpenSSL command. Keep `~/Library/Application Support/Obox/Identity` private.
- `HTTP.swift` handles a bounded subset of HTTP/1.1 over TLS. `Session.swift` serves the bundled browser UI in `Web/`, checks pairing and handles authenticated requests. There is no file server or generic command endpoint.
- `AgentRunner.swift` sends one task at a time to an installed command over standard input and reads the final reply from structured output.
- `Desktop.swift` uses ScreenCaptureKit and macOS input events. `DesktopTools.swift` exposes Mac tools to the agent over standard input and output. A per-task local message port forwards requests to the app with the macOS permissions.

## Artwork and website

The [Box Buddy SVG](../site/obox.svg) is editable. The build uses its [1024 × 1024 PNG export](../Resources/BoxBuddy.png) to create Mac icons. The browser uses a 180 × 180 copy in `Web/obox.png`, also used as `site/apple-touch-icon.png`. The menu bar uses a monochrome version.

[obox.dev](https://obox.dev) is a static product page. The Mac serves the browser controller separately. The public site has no pairing endpoint, analytics, API keys or build step.

From the repo root, run `python3 -m http.server 8000 --bind 127.0.0.1 --directory site` and open [localhost](http://127.0.0.1:8000/). To self-host, serve `site/` at the web root. For Vercel, select `site` as the root directory and Other as the framework. Update release links in `site/index.html`, the README and this guide when publishing.

[Geist](https://github.com/vercel/geist-font) comes from Fontsource under the [SIL Open Font License](../site/Geist-LICENSE.txt). The Apple and GitHub marks come from [Simple Icons](https://github.com/simple-icons/simple-icons) under [CC0](https://github.com/simple-icons/simple-icons/blob/develop/LICENSE.md). Trademarks belong to their respective owners.
