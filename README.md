<img src="site/obox.svg" alt="Box Buddy" width="80">

# Obox

Give Claude Code or Codex a Mac of its own. Send a task from your phone or laptop, watch the main display, and take over when you need to.

**One menu bar app for macOS. One browser on your network.** No Obox account, hosted relay, or controller install.

[Website](https://obox.dev) · [**Download Obox for Mac**](https://github.com/nathanchengx/obox/releases/download/v0.1.2/Obox.dmg) · [Checksum](https://github.com/nathanchengx/obox/releases/download/v0.1.2/Obox.dmg.sha256) · [Source](https://github.com/nathanchengx/obox/archive/refs/tags/v0.1.2.zip)

macOS 14+ · Apple silicon and Intel · MIT · Early access

![Obox in a browser with a Mac mini display on the left and a conversation on the right](docs/desktop.png)

*Example session captured in Chrome with a simulated display and agent reply.*

## Get started

Use a Mac on a trusted network. The other device only needs a modern browser. No phone app or GitHub login is required for the direct download.

1. **Install the driver.** Open the disk image and drag **Obox Driver** into Applications. The app is Developer ID signed and notarized by Apple. If you have an earlier preview, quit it and replace it with this version.
2. **Start sharing.** Choose a project folder and network address. Select **Start sharing**. To try it on one computer, pick **This Mac only**.
3. **Pair a browser.** On the same network, scan the QR code or open the displayed HTTPS address and enter the six digits. On first connection, check the self-signed certificate as described below.
4. **Send a task.** Choose an agent and try “Summarize this project and tell me how to run its tests.” You can close the tab and return to the same session while sharing stays on.

## Choose how to run it

Choose **Agents** on the Mac before starting a session. The browser cannot change this setting.

| Mode | What you need on the Mac |
| --- | --- |
| Installed agents | Sign in to [Codex CLI](https://developers.openai.com/codex/cli/) or [Claude Code](https://code.claude.com/docs/en/overview). Choose either available agent in the browser. Normal provider limits and charges apply. |
| Codex + local Ollama model | Install the [open-source Codex CLI](https://github.com/openai/codex), start [Ollama](https://github.com/ollama/ollama), and choose a downloaded model that supports tools. Obox lists models from the local Ollama server on port 11434 and starts Codex with its OSS provider. No hosted AI plan is needed. |
| Desktop only | No agent or model required. Enable **Share screen** to start. This mode hides chat and disables agent launches. |

## See and control the Mac

Click Box Buddy in the menu bar. Enable **Share screen** for the main display and grant Screen Recording if prompted. **Allow browser and agent control** additionally requires Accessibility. Close the driver window to resume screen sharing. macOS may ask you to reopen the app after granting permission.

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

Install Xcode Command Line Tools with `xcode-select --install` if needed. Unzip the [source archive](https://github.com/nathanchengx/obox/archive/refs/tags/v0.1.2.zip) and double-click **Build Obox.command** to compile and launch it, or use the terminal commands below.

The Swift package uses macOS frameworks. Browser assets are plain HTML, CSS and JavaScript. No npm install is required.

```sh
git clone https://github.com/nathanchengx/obox.git
cd obox
swift test
./scripts/build.sh --dmg
open "dist/Obox Driver.app"
```

To create a universal image with a compatible Xcode toolchain, run `OBOX_UNIVERSAL=1 ./scripts/build.sh --dmg`. Find the image and checksum in `dist/`. To verify a downloaded build, put the image and checksum in the same directory and run `shasum -a 256 -c Obox.dmg.sha256` there.

Tests use temporary directories, local CLI doubles and a loopback HTTPS server. They require no AI accounts or active screen capture. See [testing and troubleshooting](docs/guide.md) for manual checks and project structure.

To publish a signed and notarized build, follow the [release guide](docs/releasing.md).

## License

The entire Obox driver, browser controller, desktop tools, tests, build scripts and icon source are [MIT licensed](LICENSE). Obox has no proprietary server component. macOS, optional third-party agents and models are separate and keep their own licenses.
