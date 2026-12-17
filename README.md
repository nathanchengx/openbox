# Obox

Give Claude Code or Codex a Mac of its own. Send a task from your phone or laptop, watch the main display, and take over when you need to.

**One menu bar app for macOS. One browser on your network.** No Obox account, hosted relay, or controller install.

![Obox in a browser with a Mac mini display on the left and a conversation on the right](docs/desktop.png)

*Example session captured in Chrome with a simulated display and agent reply.*

## Get started

Use a Mac running macOS 14 or later, on a trusted home or office network. For chat, install and sign in to [Codex CLI](https://developers.openai.com/codex/cli/) or [Claude Code](https://code.claude.com/docs/en/overview) on that Mac. Normal provider usage limits and charges apply.

1. **Install the driver.** [Download the source](https://github.com/nathanchengx/obox/archive/refs/heads/main.zip), unzip it, and double-click **Build Obox.command** with Xcode Command Line Tools installed. The script opens the app and shows it in Finder. You can move it to Applications.
2. **Start sharing.** Choose a project folder and network address. Select **Start sharing**. To try it on one computer, pick **This Mac only**.
3. **Pair a browser.** On the same network, scan the QR code or open the displayed HTTPS address and enter the six digits. On first connection, check the self-signed certificate as described below.
4. **Send a task.** Choose an agent and try “Summarize this project and tell me how to run its tests.” You can close the tab and return to the same session while sharing stays on.

For a prebuilt test image, open the latest successful main build in [Actions](https://github.com/nathanchengx/obox/actions/workflows/check.yml) and download its **Obox-macOS** artifact while available. GitHub requires sign-in for artifacts. These are development builds with an ad hoc signature. They are not notarized by Apple. Build locally if Gatekeeper blocks a downloaded build.

## See and control the Mac

Open the box icon in the menu bar. Enable **Share screen** for the main display and grant Screen Recording if prompted. **Allow browser and agent control** additionally requires Accessibility. Close the driver window to resume screen sharing. macOS may ask you to reopen the app after granting permission.

- Select **Take control** to click, double-click, right-click, scroll or type. On touchscreens, long-press for a right-click and swipe to scroll. Taking control during a task asks you to stop the task first.
- Choose **Release control** to return to chat. If control is enabled, new agent tasks can request screenshots and mouse or keyboard actions through the built-in MCP tools.
- **Disconnect** revokes the browser session, clears its chat and stops the current task. **Stop sharing** on the Mac also closes the listener. Closing the tab alone leaves the task running. Opening at login never starts sharing automatically.

<p align="center">
  <img src="docs/pair.png" width="250" alt="Pair your browser with a six-digit code">
  &nbsp;&nbsp;
  <img src="docs/phone.png" width="250" alt="Simulated session on a phone-sized screen">
</p>

## Before pairing

**Only pair a browser you trust to use your Mac.** The selected workspace is the agent’s starting directory. It does not isolate the rest of the machine. A dedicated Mac or standard macOS user account with a test folder is a good starting point.

- The driver generates its own HTTPS certificate. Compare the browser certificate’s SHA-256 fingerprint with **Check certificate** on the Mac before entering a code. If you cannot verify the fingerprint or it differs, cancel pairing. A change to the Mac’s network addresses can regenerate the certificate.
- Keep the pairing code and QR private. One code pairs one browser, expires in five minutes and allows five attempts. Sessions expire after 12 hours or sooner if the session cookie is lost. If a browser goes missing, stop sharing on the Mac.
- Obox connects directly over the selected local IPv4 subnet. Avoid public Wi-Fi. Never forward the port to the internet. Your AI provider may receive prompts, file content, and screenshots during a task. Its login and transcript settings still apply.

## Scope of this first version

One Mac, one browser session, one active task. The browser fetches compressed display snapshots a few times per second. There is no audio, video codec, virtual display, or cloud relay. Leave the Mac awake. Desktop access needs an unlocked graphical session with a display.

Obox shows the latest 40 messages in memory and resumes a separate CLI conversation per provider. CLI replies appear when a task finishes. Tasks time out after 30 minutes. Commands that require interactive approval may be denied. Clearing a conversation forgets its IDs in Obox. It does not erase CLI history or undo completed work.

## Build and test

The Swift package uses macOS frameworks. Browser assets are plain HTML, CSS and JavaScript. No npm install is required.

```sh
git clone https://github.com/nathanchengx/obox.git
cd obox
swift test
./scripts/build.sh --dmg
open "dist/Obox Driver.app"
```

Tests use temporary directories, local CLI doubles and a loopback HTTPS server. They require no AI accounts or active screen capture. See [testing and troubleshooting](docs/guide.md) for manual checks and project structure.

## License

[MIT](LICENSE). Codex and Claude Code are installed separately and have their own terms.
