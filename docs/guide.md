# Open Box guide

[Quick start](../README.md#on-your-mac) · [Troubleshooting](#troubleshooting) · [Build and test](#build-and-test)

## Choose a mode

Choose an **Agent** in Open Box Driver before sharing.

| Agent | Setup on the Mac |
| --- | --- |
| Codex (preselected) | Install [Codex CLI](https://developers.openai.com/codex/cli/), run `codex` in Terminal and sign in with your subscription account. |
| Claude Code | Install [Claude Code](https://code.claude.com/docs/en/overview), run `claude` in Terminal and sign in with your subscription account. |
| Codex + Ollama | Install [Codex CLI](https://github.com/openai/codex) and start [Ollama](https://github.com/ollama/ollama). Choose a downloaded model that supports tools. No hosted AI plan is required. |
| Desktop only | No agent needed. This mode hides chat and disables agent launches. |

If both Codex and Claude Code are installed, you can switch between them in the browser when using either as the default. The Mac handles sign-in. Your provider’s usage limits and charges apply.

For local inference, Open Box lists models from Ollama on port 11434 and starts Codex with `--oss --local-provider ollama --model <name>`. Tool and screenshot support depends on the model. If you stop Ollama or remove the model, the task can fail. Open Box never switches to a paid agent automatically. Tools may still access the internet.

## Pair safely

1. Click **Allow** next to **Screen sharing** and grant macOS Screen Recording access to Open Box Driver. Reopen the app if prompted.
2. For optional desktop control, allow **Mouse and keyboard** and grant Accessibility. You can do this during a session too.
3. **Local network** is a permission in Open Box Driver. It defaults to **This Mac only**. To pair a phone or laptop, click **Allow**. If the Mac has multiple addresses or uses a shared address range, choose a trusted address when prompted.
4. Click **Start sharing** to get a pairing code. Granting permissions alone never starts sharing.

- Use a trusted private network. Both devices need the same local IPv4 subnet. Avoid public Wi-Fi and never forward port 9437 to the internet.
- Open the HTTPS address shown in the driver. **Copy** copies just the address. **This Mac only** shows a local address and code without a QR code.
- Open Box generates a self-signed certificate. Compare its SHA-256 fingerprint in your browser with **Check certificate** in the driver before accepting a warning. Cancel if you cannot verify a match. A network change can regenerate the certificate.
- Enter the six digits, or scan the QR code on a verified connection. Keep both private. Each code pairs one browser, expires after five minutes and allows five attempts.
- A session lasts up to 12 hours. If you lose the device, click **Stop sharing** on the Mac.

Open Box creates `~/Library/Application Support/Obox/Workspace` automatically. Agents start there and may access other files as your macOS user. Consider a dedicated Mac or standard user account. The browser connects directly to your Mac without an Open Box relay. Your AI provider may receive task text, file contents and screenshots.

## Use the desktop

1. Keep the Mac awake and unlocked with an active display. The Driver window hides after pairing. Click Box Buddy in the menu bar to pause the view. Close the window to resume.
2. **Mouse and keyboard** starts off. Click **Allow** and grant Accessibility for computer use. If the row still says **Off**, click **Allow** again. New agent tasks can then request screenshots and interact with the entire desktop through Open Box’s MCP tools.
3. Close the Driver window. In the browser, select **Take control**. Stop any active task first. Click, double-click, scroll or type. On a touchscreen, long-press for a right-click and swipe to scroll. Choose **Release control** when you finish. To revoke browser and agent control immediately, turn off **Mouse and keyboard** on the Mac.

Open Box sends compressed snapshots of the main display a few times per second. It has no audio, video stream or virtual display.

## End a session

**Disconnect** in the browser ends pairing, clears the chat, stops the current task and turns off **Mouse and keyboard**. The Driver keeps listening.

**Stop sharing** on the Mac also closes the listener and resets **Local network** to **This Mac only**. Clicking **Turn off** next to **Local network** ends network sharing too.

Right-click Box Buddy in the Mac menu bar to choose **Open at Login** or quit the app. Opening at login leaves sharing off.

Closing a tab leaves the task running. Reopen the address in the same browser to resume while the session cookie is valid. Open Box supports one browser and one active task at a time. Replies appear when the task finishes. Tasks time out after 30 minutes. Commands that require interactive approval may be denied.

Open Box keeps the latest 40 messages in memory and resumes a separate conversation per provider. Clearing chat forgets the conversation IDs in Open Box. Existing files, completed actions and the agent’s own history remain.

## Troubleshooting

| Problem | Try this |
| --- | --- |
| No QR code | **This Mac only** is the default. Connect to Wi-Fi or Ethernet, stop sharing, allow **Local network** in the Driver and click **Start sharing** again. |
| Browser cannot reach the Mac | Check the current address and subnet. Guest Wi-Fi often blocks connections between devices. Check that the macOS firewall permits incoming connections for Open Box Driver. |
| Code expired or cookie lost | Choose **Get a new pairing code**. If the Mac still says **Connected**, stop sharing, allow **Local network** for other devices and start again. |
| No agent or no reply | Run the command in Terminal on the Mac and verify sign-in. Open Box checks common Homebrew, npm and user bin directories plus its launch PATH. Finder may have a different PATH from Terminal. |
| No pairing code | Grant Screen Recording to Open Box Driver in System Settings → Privacy & Security. Reopen the app if prompted and click **Start sharing** again. |
| Blank desktop | Unlock the Mac, check for an active display and close the Driver window. |
| Agent cannot click or type | Check **Mouse and keyboard** in the Driver and Accessibility on the Mac. Close the Driver window before starting a new task. macOS or the agent may block some actions. |
| Sharing fails to start | Check that port 9437 is free. After changing networks, allow **Local network** again before restarting sharing. |

When reporting a problem, omit pairing codes, cookies, private keys, screenshots of personal content, prompts and credentials.

## Build and test

Install Xcode Command Line Tools with `xcode-select --install` if needed. Use a current macOS SDK and Swift 5.10 or later. Download the [source archive](https://github.com/nathanchengx/obox/archive/refs/tags/v0.1.7.zip), unzip it and double-click **Build Open Box.command** to compile and launch the app. Or run the following in Terminal.

```sh
git clone https://github.com/nathanchengx/obox.git
cd obox
swift test
./scripts/build.sh --dmg
open "dist/Open Box Driver.app"
```

Tests use temporary directories, simulated agents and a loopback HTTPS server. They need no AI accounts or active screen capture. The browser uses plain HTML, CSS and JavaScript with no npm install.

For a universal image with a compatible Xcode toolchain, run `OBOX_UNIVERSAL=1 ./scripts/build.sh --dmg`. The image and checksum appear in `dist/`. To verify a download, place both files together and run `shasum -a 256 -c Open-Box.dmg.sha256` in that directory. See the [release guide](releasing.md) for Developer ID signing and Apple notarization.

### Test with two devices

1. Show only test content on the Mac. Allow **Local network**, leave **Mouse and keyboard** off and start sharing. Verify the certificate and pair a phone. Confirm a second browser cannot reuse the code.
2. Ask the default agent to draft a short itinerary. Refresh the tab, check the conversation, stop a task and switch providers if both are installed.
3. Open a blank document on the Mac. Enable **Mouse and keyboard**, grant Accessibility, close the Driver window, take control, type sample text and release control.
4. With only test content visible, ask the agent to inspect the screen and type into the document. This may send the display to the provider and consume plan usage.
5. Reopen the Driver window and confirm the view pauses. Turn off **Mouse and keyboard**, close the window and verify the browser can only view the desktop. Stop sharing and confirm **This Mac only** is restored. Allow **Local network** again, restart sharing and verify the old session cookie fails.

## Source layout

Under [Sources/OboxDriver](../Sources/OboxDriver) you’ll find the following components.

- `Driver.swift` and `DriverView.swift` manage the menu bar app and sharing controls.
- `NetworkIdentity.swift` generates a per-Mac TLS identity with the system OpenSSL command. Keep `~/Library/Application Support/Obox/Identity` private.
- `HTTP.swift` handles a bounded subset of HTTP/1.1 over TLS. `Session.swift` serves the bundled browser UI in `Web/`, checks pairing and handles authenticated requests. There is no file server or generic command endpoint.
- `AgentRunner.swift` sends one task at a time to an installed command over standard input and reads the final reply from structured output.
- `Desktop.swift` uses ScreenCaptureKit and macOS input events. `DesktopTools.swift` exposes five tools to the agent over standard input and output. A per-task local message port forwards requests to the app with the macOS permissions.

## Artwork and website

The [Box Buddy SVG](../site/obox.svg) is editable. The build uses its [1024 × 1024 PNG export](../Resources/BoxBuddy.png) to create Mac icons. The browser uses a 180 × 180 copy in `Web/obox.png`, also used as `site/apple-touch-icon.png`. The menu bar uses a monochrome version.

[obox.dev](https://obox.dev) is a static product page. The Mac serves the browser controller separately. The public site has no pairing endpoint, analytics, API keys or build step.

From the repo root, run `python3 -m http.server 8000 --bind 127.0.0.1 --directory site` and open [localhost](http://127.0.0.1:8000/). To self-host, serve `site/` at the web root. For Vercel, select `site` as the root directory and Other as the framework. Update release links in `site/index.html`, the README and this guide when publishing.

[Geist](https://github.com/vercel/geist-font) comes from Fontsource under the [SIL Open Font License](../site/Geist-LICENSE.txt). The Apple and GitHub marks come from [Simple Icons](https://github.com/simple-icons/simple-icons) under [CC0](https://github.com/simple-icons/simple-icons/blob/develop/LICENSE.md). Trademarks belong to their respective owners.
