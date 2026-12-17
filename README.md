<img src="site/obox.svg" alt="Box Buddy" width="64">

# Open Box

Run Codex or Claude Code on your Mac. Send tasks from any phone or laptop on the same network. You only install Open Box on the Mac.

[**Download Open Box for Mac**](https://github.com/nathanchengx/obox/releases/download/v0.1.6/Open-Box.dmg) · [Checksum](https://github.com/nathanchengx/obox/releases/download/v0.1.6/Open-Box.dmg.sha256) · [Source](https://github.com/nathanchengx/obox/archive/refs/tags/v0.1.6.zip) · [Website](https://obox.dev)

macOS 14+ · Apple silicon and Intel · Open source · [MIT](LICENSE)

## On your Mac

**Upgrading?** Quit Obox Driver and replace it with Open Box Driver in Applications. Run only one copy at a time.

1. Drag **Open Box Driver** into Applications and open it.
2. Install [Codex CLI](https://developers.openai.com/codex/cli/) or [Claude Code](https://code.claude.com/docs/en/overview) on this Mac. In Terminal, run `codex` or `claude` and sign in with your subscription account. Already signed in? Skip this step.
3. Check **Network** and **Agent**. Codex is the default. You can also choose Claude Code, a [local Ollama model or Desktop only](docs/guide.md#choose-a-mode).
4. For clicks and typing, click **Allow** next to **Computer use** and grant Accessibility. This is optional and you can do it later.
5. Click **Allow** next to **Screen sharing** and grant macOS Screen Recording access. Reopen the app if prompted. When the row says **Ready**, click **Start sharing**.

## In your browser

On the same trusted network, open the HTTPS address shown on the Mac. Compare the browser certificate’s SHA-256 fingerprint with **Check certificate** in Open Box Driver. If you can’t verify a match, stop.

Enter the six digits or scan the QR code on a verified connection. The Driver window hides after pairing. Click Box Buddy in the menu bar to pause the view. Close the window to resume.

Try “Plan a day in Kyoto.” If you have both agents installed, you can switch between them in chat. Open Box uses the agent’s login on the Mac. Your plan’s limits and any usage charges apply.

<p align="center">
  <img src="docs/pair.png" width="250" alt="Pair your browser with a six-digit code">
  &nbsp;&nbsp;
  <img src="docs/phone.png" width="250" alt="Example chat on a phone">
</p>

## Optional control

**Computer use** lets the browser and agents click and type anywhere on the Mac. Close the Driver window and choose **Take control** in the browser. Turn **Computer use** off on the Mac to revoke control immediately. It resets when you disconnect or stop sharing.

![Example Open Box session in a browser with the Mac desktop enabled](docs/desktop.png)

*Screenshots show a simulated session.*

## What you’re sharing

- Pair only a browser you trust. Agents run as you and may access files outside their workspace.
- The browser connects directly to the Mac. Your AI provider may still receive prompts, files and screenshots.
- **Stop sharing** on the Mac ends access and stops the current task. Closing the browser tab leaves the task running.

Right-click Box Buddy in the menu bar to choose **Open at Login** or quit the app.

[Local models and desktop-only mode](docs/guide.md#choose-a-mode) · [Troubleshooting](docs/guide.md#troubleshooting) · [Build and test](docs/guide.md#build-and-test) · [Release guide](docs/releasing.md)

Open Box Driver, the browser interface, desktop tools, tests, build scripts and artwork are [MIT licensed](LICENSE). macOS, third-party agents and models have their own licenses.
