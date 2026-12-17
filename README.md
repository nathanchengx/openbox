<img src="site/obox.svg" alt="Box Buddy" width="64">

# Open Box

Tell Obox what to do from any browser on the same trusted private network. Obox uses Codex or Claude Code to work in apps on your Mac. Only the Mac needs the Driver.

[**Download Open Box for Mac**](https://github.com/nathanchengx/openbox/releases/download/v0.1.14/Open-Box.dmg) · [Checksum](https://github.com/nathanchengx/openbox/releases/download/v0.1.14/Open-Box.dmg.sha256) · [Source](https://github.com/nathanchengx/openbox/archive/refs/tags/v0.1.14.zip) · [Website](https://obox.dev)

macOS 14+ · Apple silicon and Intel · Open source · [MIT](LICENSE)

## On your Mac

**Upgrading?** Finish your session, quit the Driver from the menu bar and replace it in Applications. Run only one copy at a time.

1. Open the DMG, drag **Open Box Driver** into Applications and launch it from there. The app is signed and notarized.
2. For AI commands, Open Box detects standalone and bundled copies of Codex and Claude Code. Sign in to your chosen CLI on this Mac. If needed, install [Codex CLI](https://developers.openai.com/codex/cli/) or [Claude Code](https://code.claude.com/docs/en/overview).
3. Choose an **Agent**. Codex is the default. You can also choose Claude Code, a [local Ollama model or Desktop only](docs/guide.md#choose-a-mode).
4. Click **Allow** next to **Screen sharing** and grant macOS Screen Recording access. Reopen the app if prompted.
5. To let your agent click and type in Mac apps, allow **Mouse and keyboard** and grant Accessibility. Grant access within two minutes. During setup the Driver reopens and checks access before showing a neon-green **Allowed** badge. Hide the Driver window to enable input. Chat works with this off.
6. To pair a phone or laptop, click **Allow** next to **Local network**. Choose a trusted address if prompted. Leave it off for **This Mac only** (`https://localhost:9437` on the Mac, no QR code).
7. Click **Start sharing** to get a pairing code. macOS may ask for Local Network access so Bonjour can advertise `obox.local` on your chosen network.

## In your browser

1. Scan the QR code or use **Copy** to paste the Driver’s address into your browser. Open `https://obox.local:9437` only if the Driver shows it. If it won’t open, use the numeric address shown on the Mac. The QR code contains only that numeric address.
2. Compare the certificate’s SHA-256 fingerprint in your browser with **Check certificate** on the Mac. If you can’t verify a match, stop.
3. Enter the six-digit code from the Mac and select **Connect**. If the four digits shown in the browser match those in the Driver, click **Approve** on the Mac within 60 seconds.

## Ask in chat

With **Mouse and keyboard** enabled, ask “Show me the PDFs in Downloads.” Then describe the one you want. In the [Finder demo](https://obox.dev/#demo), “Open the one with the bridge” picks out one of three Big Sur posters.

Send follow-ups while Obox works. It handles them in order. For example, after creating a poster, “Show me the poster” opens it in Preview on the Mac. Remove individual queued messages with ×. Stop cancels the task and all waiting messages.

If both agents are installed, you can switch between them in chat. Each has its own conversation. Open Box uses the agent’s login on the Mac. Your plan’s limits and any usage charges apply.

The Driver window hides after pairing. Reopening it keeps the desktop and chat live. The Driver itself stays out of the video, and remote mouse and keyboard input is disabled while its settings are visible. Use **Stop sharing** to disconnect.

<p align="center">
  <img src="docs/pair.png" width="250" alt="Pair your browser with a six-digit code">
  &nbsp;&nbsp;
  <img src="docs/phone.png" width="250" alt="Example chat on a phone">
</p>

## Watch your agent work

With **Mouse and keyboard** allowed and Driver settings hidden, your agent can open and switch apps, use keyboard shortcuts, drag items, and click and type on your Mac. Try “Open obox.dev in Chrome, then switch to Finder.” In the Desktop toolbar, **Show cursor and clicks** toggles the pointer and click highlights. This only changes your view.

![Obox opens the Big Sur bridge poster in Preview after a follow-up request](docs/desktop.png)

*Screenshots illustrate a simulated session and may omit the approval step.*

**Want to step in?** Select **Take control** in the browser. If a task is running, confirm that you want to stop it first. Choose **Release control** to return to chat. To revoke desktop control for both the browser and the agent, right-click the Open Box menu bar icon and choose **Disable Mouse and Keyboard**.

## What you’re sharing

- Pair only a browser you trust. It can see your main display and send tasks. Never forward the sharing port to the internet.
- Agents run as your Mac user, even with **Mouse and keyboard** off. Open Box doesn’t sandbox them. They may access other files, and your AI provider may receive prompts, files and screenshots.
- [Pairing](docs/guide.md#pair-safely) allows one browser at its original IP address. A session ends after eight hours or 15 minutes without authenticated requests. An open browser polling for updates counts as activity.
- **Disconnect** in the browser or **Stop sharing** on the Mac ends the session, stops the task and turns off both network access and control. Closing a tab alone leaves the task running until the session ends.
- If the Mac locks, sleeps or loses the selected network address, pair again.

Right-click Box Buddy in the menu bar to choose **Open at Login** or quit the app.

[Local models and desktop-only mode](docs/guide.md#choose-a-mode) · [Troubleshooting](docs/guide.md#troubleshooting) · [Build and test](docs/guide.md#build-and-test) · [Release guide](docs/releasing.md)

Open Box Driver, the browser interface, desktop tools, tests, build scripts and artwork are [MIT licensed](LICENSE). macOS, third-party agents and models have their own licenses.
