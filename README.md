<img src="site/obox.svg" alt="Box Buddy" width="64">

# Open Box

Control your Mac with AI agents from a browser on the same trusted private network. Watch Codex or Claude Code click and type, or take over yourself. You only install Open Box on the Mac.

[**Download Open Box for Mac**](https://github.com/nathanchengx/openbox/releases/download/v0.1.10/Open-Box.dmg) · [Checksum](https://github.com/nathanchengx/openbox/releases/download/v0.1.10/Open-Box.dmg.sha256) · [Source](https://github.com/nathanchengx/openbox/archive/refs/tags/v0.1.10.zip) · [Website](https://obox.dev)

macOS 14+ · Apple silicon and Intel · Open source · [MIT](LICENSE)

## On your Mac

**Upgrading?** Quit Obox Driver and replace it with Open Box Driver in Applications. Run only one copy at a time.

1. Drag **Open Box Driver** into Applications and open it.
2. Install [Codex CLI](https://developers.openai.com/codex/cli/) or [Claude Code](https://code.claude.com/docs/en/overview) on this Mac. In Terminal, run `codex` or `claude` and sign in with your subscription account. Already signed in? Skip this step.
3. Choose an **Agent**. Codex is the default. You can also choose Claude Code, a [local Ollama model or Desktop only](docs/guide.md#choose-a-mode).
4. Click **Allow** next to **Screen sharing** and grant macOS Screen Recording access. Reopen the app if prompted.
5. For optional control, allow **Mouse and keyboard** and grant Accessibility.
6. To pair a phone or laptop, click **Allow** next to **Local network**. Choose a trusted address if prompted. Leave it off for **This Mac only** (`https://localhost:9437` on the Mac, no QR code).
7. Click **Start sharing** to get a pairing code. macOS may ask for Local Network access so Bonjour can advertise `obox.local` on your chosen network.

## In your browser

1. Scan the QR code or use **Copy** to paste the Driver’s address into your browser. Open `https://obox.local:9437` only if the Driver shows it. If it won’t open, use the numeric address shown on the Mac. The QR code contains only that numeric address.
2. Compare the certificate’s SHA-256 fingerprint in your browser with **Check certificate** on the Mac. If you can’t verify a match, stop.
3. Enter the six-digit code from the Mac and select **Connect**. If the four digits shown in the browser match those in the Driver, click **Approve** on the Mac within 60 seconds.

The Driver window hides after pairing. Click Box Buddy in the menu bar to hide the desktop and chat history from the browser and block new tasks. An active task may continue. Close the window to resume.

In the Desktop toolbar, **Show cursor and clicks** toggles the pointer and click highlights. This only changes your view.

Try “Plan a day in Kyoto.” If you have both agents installed, you can switch between them in chat. Open Box uses the agent’s login on the Mac. Your plan’s limits and any usage charges apply.

<p align="center">
  <img src="docs/pair.png" width="250" alt="Pair your browser with a six-digit code">
  &nbsp;&nbsp;
  <img src="docs/phone.png" width="250" alt="Example chat on a phone">
</p>

## Optional control

**Mouse and keyboard** lets the browser and agents click and type anywhere on the Mac. You can allow it before or during a session. Close the Driver window and choose **Take control** in the browser. Click **Turn off** beside **Mouse and keyboard** on the Mac to revoke control immediately.

![Example Open Box session in a browser with the Mac desktop enabled](docs/desktop.png)

*Screenshots illustrate a simulated session and may omit the approval step.*

## What you’re sharing

- Pair only a browser you trust. It can see your main display and send tasks. Never forward the sharing port to the internet.
- Agents run as your Mac user, even with **Mouse and keyboard** off. Open Box doesn’t sandbox them. They may access other files, and your AI provider may receive prompts, files and screenshots.
- [Pairing](docs/guide.md#pair-safely) allows one browser at its original IP address. A session ends after eight hours or 15 minutes without authenticated requests. An open browser polling for updates counts as activity.
- **Disconnect** in the browser or **Stop sharing** on the Mac ends the session, stops the task and turns off both network access and control. Closing a tab alone leaves the task running until the session ends.
- If the Mac locks, sleeps or loses the selected network address, pair again.

Right-click Box Buddy in the menu bar to choose **Open at Login** or quit the app.

[Local models and desktop-only mode](docs/guide.md#choose-a-mode) · [Troubleshooting](docs/guide.md#troubleshooting) · [Build and test](docs/guide.md#build-and-test) · [Release guide](docs/releasing.md)

Open Box Driver, the browser interface, desktop tools, tests, build scripts and artwork are [MIT licensed](LICENSE). macOS, third-party agents and models have their own licenses.
