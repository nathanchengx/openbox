# Driver guide

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Only “This Mac only” appears | Connect the Mac to Wi-Fi or Ethernet. Obox supports private IPv4, link-local and shared-address networks. On a shared-address network you must explicitly choose the interface. |
| Browser cannot reach the Mac | Both devices must be on the same subnet. Guest Wi-Fi often blocks device-to-device traffic. Use the current address shown by the driver. Check macOS Local Network access and the firewall for Obox Driver. |
| Code expired, or you closed a private tab | Request a new code on the Mac. If it still shows Paired, stop sharing and start again. |
| No agent appears | Run the CLI directly on the Mac and check its login. Obox checks common Homebrew, npm, and user bin directories, plus its launch PATH. Finder may see a different PATH from your terminal. |
| The desktop stays blank | Unlock the host, check Screen Recording in System Settings, then close the driver panel. Check that the Mac has an active display. Screen and control switches reset when the session ends. |
| An agent cannot click or type | Check both access switches, Accessibility, and the active display. Close the driver panel before starting a new turn. Some operations are blocked by macOS or the CLI. |
| A build fails | Use a current macOS SDK and Swift 5.10 or later. Run `xcode-select --install` if the command line tools are missing. |
| Server cannot start | Check that port 9437 is free on the selected address. After changing Wi-Fi, stop sharing and start again. |

## Running with local inference

Start Ollama with a downloaded model on the host and install Codex CLI. In the driver, open **Agents → Codex + local Ollama model** and choose the model. Only the Mac can change models. Obox launches Codex with `--oss --local-provider ollama --model` and that selection. The local model determines how well tools and screenshots work. Removing a model or stopping Ollama can interrupt the task. There is no automatic switch to a paid agent.

Local inference does not prevent an agent from accessing internet resources through its tools. Use **Desktop only** to disable agent launches.

## Layout

- `Driver.swift` and `DriverView.swift` own the menu bar app and explicit sharing controls.
- `NetworkIdentity.swift` generates a per-Mac TLS identity with the system OpenSSL command. The private key stays under `~/Library/Application Support/Obox/Identity`. Keep that directory private. The default workspace is its sibling `Workspace`.
- `HTTP.swift` handles a bounded subset of HTTP/1.1 over TLS. `Session.swift` serves the bundled controller and icon, checks pairing, and dispatches authenticated requests. There is no file server or generic command endpoint.
- `AgentRunner.swift` launches one installed CLI at a time, writes the task on standard input, and reads the final reply from structured output.
- `Desktop.swift` uses ScreenCaptureKit and macOS input events. `DesktopTools.swift` exposes five tools over standard input and output to the current CLI. A per-turn local message port hands requests to the app that holds the permissions.
- `Web/` contains the browser controller. The driver serves it directly.

## Box Buddy artwork

The editable [Box Buddy SVG](../site/obox.svg) is the source for the website logo. The build uses its 1024 × 1024 [PNG export](../Resources/BoxBuddy.png) to create the Mac icon set. The browser controller bundles a 180 × 180 copy in `Web/obox.png`, also used as `site/apple-touch-icon.png`. The menu bar uses a simplified monochrome shape for each sharing state.

## Manual test with two devices

1. Choose a disposable workspace and keep desktop sharing off. Connect from a phone on the same network, verify the certificate and pair. Confirm a second browser cannot reuse the code.
2. Ask the selected CLI to list the workspace. Refresh the tab and verify the conversation remains. Stop a running task and switch providers if both are installed.
3. Open a blank document on the Mac. Enable screen and control permissions, then hide the driver. Check the desktop, enter manual control, click the document and type sample text. Release control.
4. With only test content visible, ask an agent to inspect the screen and type into that document. Check the result on the Mac. This can send the display to the configured AI provider and consume plan usage.
5. Open the driver panel and confirm frames pause. Stop sharing and confirm the browser loses access. Start again and verify that the previous browser cookie no longer works.

When reporting a problem, omit pairing codes, session cookies, private keys, personal screenshots, prompts and CLI credentials.

## Public website

[obox.dev](https://obox.dev) is a static product page. The browser controller lives separately in `Sources/OboxDriver/Web` and runs on the user's Mac. The public website has no pairing endpoint, analytics, API keys or build step.

To preview the website, run `python3 -m http.server 8000 --bind 127.0.0.1 --directory site` from the repo root and visit [localhost](http://127.0.0.1:8000/). To self-host, serve the contents of `site/` at the web root. For Vercel, choose `site` as the root directory and Other as the framework.

When publishing a new app release, update the version and GitHub download links in `site/index.html` and the README. The three simulated screens in `site/` are copies of the PNGs in `docs/`.

The page bundles [Geist](https://github.com/vercel/geist-font) from Fontsource under the [SIL Open Font License](../site/Geist-LICENSE.txt). The Apple and GitHub marks are from [Simple Icons](https://github.com/simple-icons/simple-icons) under [CC0](https://github.com/simple-icons/simple-icons/blob/develop/LICENSE.md). Trademarks belong to their respective owners.
