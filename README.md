<img src="site/obox.svg" alt="Box Buddy" width="64">

# Open Box

Run Codex or Claude Code on your Mac. Send tasks from any phone or laptop on the same network. You only install Open Box on the Mac.

[**Download Open Box for Mac**](https://github.com/nathanchengx/obox/releases/download/v0.1.4/Open-Box.dmg) · [Checksum](https://github.com/nathanchengx/obox/releases/download/v0.1.4/Open-Box.dmg.sha256) · [Source](https://github.com/nathanchengx/obox/archive/refs/tags/v0.1.4.zip) · [Website](https://obox.dev)

macOS 14+ · Apple silicon and Intel · Open source · [MIT](LICENSE)

## On your Mac

**Upgrading?** Quit Obox Driver and replace it with Open Box Driver in Applications. Run only one copy at a time.

1. Drag **Open Box Driver** into Applications and open it. Click Box Buddy in the menu bar to reopen the window.
2. Install [Codex CLI](https://developers.openai.com/codex/cli/) or [Claude Code](https://code.claude.com/docs/en/overview). In Terminal, run `codex` or `claude` and sign in with the account that has your subscription. Already signed in on this Mac? Skip this step.
3. Check **Network** and **Folder**, then click **Start sharing**. Choose a private network you trust. **This Mac only** lets you try Open Box in a browser on the same Mac.

## In your browser

Open the HTTPS address shown on the Mac. Before pairing, compare the browser certificate’s SHA-256 fingerprint with **Check certificate** in Open Box Driver. If you can’t verify a match, stop.

Enter the six digits. On a verified connection, you can also scan the QR code to pair automatically. The browser opens in chat. Try “What’s in this folder?”

Open Box uses the agent signed in on the Mac. Your plan’s limits and any usage charges still apply. You don’t need an Open Box account or an API key in the browser.

<p align="center">
  <img src="docs/pair.png" width="250" alt="Pair your browser with a six-digit code">
  &nbsp;&nbsp;
  <img src="docs/phone.png" width="250" alt="Example chat on a phone">
</p>

## Optional desktop access

Open **Settings** on the Mac and turn on **Share screen**. Grant Screen Recording if prompted, then hide the driver window. **Desktop** appears in the browser. **Allow control** also gives the browser and agents mouse and keyboard access across the Mac.

![Example Open Box session in a browser with the Mac desktop enabled](docs/desktop.png)

*Screenshots show a simulated session.*

## What you’re sharing

- Pair only a browser you trust. Agents run as you and may access files outside the chosen folder.
- The browser connects directly to the Mac. Your AI provider may still receive prompts, files and screenshots.
- **Stop sharing** on the Mac ends access and stops the current task. Closing the browser tab leaves the task running.

[Local models and desktop-only mode](docs/guide.md#choose-a-mode) · [Troubleshooting](docs/guide.md#troubleshooting) · [Build and test](docs/guide.md#build-and-test) · [Release guide](docs/releasing.md)

Open Box Driver, the browser interface, desktop tools, tests, build scripts and artwork are [MIT licensed](LICENSE). macOS, third-party agents and models have their own licenses.
