import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

private let orange = Color(red: 0.83, green: 0.28, blue: 0.04)

struct DriverView: View {
    @ObservedObject var driver: Driver
    @State private var settings = false
    @State private var certificate = false
    @State private var copied = false

    private var locked: Bool { driver.sharing || driver.starting }
    private var localOnly: Bool { driver.address == .loopback }

    private var status: String {
        if driver.running { return "Agent working" }
        if driver.paired { return "Connected" }
        if driver.sharing { return "Pairing" }
        return driver.starting ? "Starting…" : "Off"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable()
                    .frame(width: 34, height: 34).accessibilityHidden(true)
                Text("Open Box Driver").font(.system(size: 18, weight: .semibold))
                Spacer()
                Circle().fill(driver.sharing ? Color.green : .secondary).frame(width: 7, height: 7)
                Text(status).font(.callout.weight(.medium)).foregroundStyle(.secondary)
            }

            if driver.sharing {
                pairing
            } else {
                Text(introduction).foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 11) {
                if !driver.sharing {
                    network
                    Divider()
                    agentChooser
                    Divider()
                }
                DisclosureGroup(isExpanded: $settings) {
                    options.padding(.top, 8)
                } label: {
                    HStack {
                        Text("Settings")
                        Spacer()
                        if !settings && driver.sharing {
                            Text(driver.control ? "Control on" : "View only").foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { settings.toggle() }
                }
            }
            .padding(14)
            .background(.background, in: RoundedRectangle(cornerRadius: 12))

            if driver.needsScreenPermission {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Screen Recording is required. Allow Open Box Driver in System Settings, then reopen it and try again.")
                    Button("Open System Settings", action: driver.showScreenSettings).buttonStyle(.link)
                }.font(.callout)
            } else if let agent = driver.mode.defaultAgent, !driver.agents.contains(agent) {
                if agent == "codex" {
                    Text("For chat, install [Codex](https://developers.openai.com/codex/cli/) and sign in on this Mac, or choose another agent.").font(.callout)
                } else {
                    Text("For chat, install [Claude Code](https://code.claude.com/docs/en/overview) and sign in on this Mac, or choose another agent.").font(.callout)
                }
            }

            if let error = driver.error {
                Text(error).foregroundStyle(.red).font(.callout)
            }
            Text(trust).font(.callout).foregroundStyle(.secondary)
            actions
        }
        .padding(20).frame(width: 386)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var introduction: String {
        if localOnly {
            return driver.choices.count > 1
                ? "To pair another device, choose a trusted network below."
                : "To pair another device, connect to private Wi-Fi or Ethernet, then choose its address below."
        }
        if driver.address.usesSharedRange {
            return "This address uses a shared range. Only share on a private network you trust."
        }
        return "Pair a browser on your network with this Mac."
    }

    private var network: some View {
        HStack {
            Label("Network", systemImage: "network")
            Spacer()
            Menu {
                ForEach(driver.choices, id: \.ip) { choice in
                    Button(choice == .loopback ? "This Mac only" : choice.ip) { driver.address = choice }
                }
            } label: {
                Text(localOnly ? "This Mac only" : driver.address.ip)
            }
            .fixedSize().disabled(locked)
        }
    }

    private var agentChooser: some View {
        HStack {
            Label("Default agent", systemImage: "terminal")
            Spacer()
            Menu {
                Button("Codex") { driver.mode = .codex }
                Button("Claude Code") { driver.mode = .claude }
                Button("Codex + local Ollama model…", action: driver.findModels)
                    .disabled(!driver.agents.contains("codex"))
                Divider()
                Button("Desktop only") { driver.mode = .desktop }
            } label: {
                Text(driver.checkingModels ? "Checking…" : driver.modeLabel)
            }
            .fixedSize().disabled(locked || driver.checkingModels)
            .popover(isPresented: $driver.pickingModel) { modelPicker }
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            if driver.sharing {
                Toggle(isOn: Binding(get: { driver.control }, set: driver.setControl)) {
                    HStack { Label("Allow control", systemImage: "cursorarrow"); Spacer() }
                }
                Divider()
            } else if let model = driver.mode.model {
                Text(model).lineLimit(1).font(.callout).foregroundStyle(.secondary)
            } else if driver.mode != .desktop {
                Text("Sign in to [Codex](https://developers.openai.com/codex/cli/) or [Claude Code](https://code.claude.com/docs/en/overview) in Terminal on this Mac to use your subscription.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Toggle("Open at login", isOn: Binding(get: { driver.login }, set: driver.setLogin))
                    .toggleStyle(.checkbox)
                Spacer()
                Button("Quit Open Box") { NSApp.terminate(nil) }.buttonStyle(.plain)
            }.foregroundStyle(.secondary).font(.callout)
        }
        .toggleStyle(.switch).controlSize(.small)
    }

    private var modelPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Choose a local model").font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(driver.models, id: \.self) { model in
                        Button(model) {
                            driver.mode = .ollama(model)
                            driver.pickingModel = false
                        }
                    }
                }
            }.frame(height: min(185, CGFloat(driver.models.count) * 33))
        }.padding()
    }

    private var trust: String {
        if driver.mode == .desktop {
            return driver.control ? "Pair only a trusted browser. It can click and type anywhere on this Mac." : "Only share your screen with a browser you trust."
        }
        if driver.control {
            return "Pair only a trusted browser. It and your agents can control this Mac. Agents may send screenshots to their provider."
        }
        return "Your paired browser will see this Mac’s screen. Agents run as you and can access your files."
    }

    private var actions: some View {
        HStack {
            if driver.running { Button("Stop task", action: driver.stopTask) }
            Button {
                settings = false
                if driver.sharing { driver.stop() } else { driver.start() }
            } label: {
                Text(driver.starting ? "Starting…" : driver.sharing ? "Stop sharing" : "Start sharing")
                    .font(.body.bold()).frame(maxWidth: .infinity).padding(.vertical, 5)
            }
            .buttonStyle(.borderedProminent).tint(driver.sharing ? .red : orange)
            .disabled(driver.starting || driver.checkingModels)
        }.controlSize(.large)
    }

    private var pairing: some View {
        VStack(alignment: .leading, spacing: 12) {
            if driver.paired {
                Button("Hide this window to resume screen sharing", action: driver.hidePanel).buttonStyle(.link)
            } else if let code = driver.code {
                HStack(spacing: 14) {
                    if !localOnly, let image = qr("\(driver.url)/#\(code)") {
                        Image(nsImage: image).interpolation(.none).resizable().frame(width: 108, height: 108)
                            .padding(8).background(.white, in: RoundedRectangle(cornerRadius: 10))
                            .accessibilityLabel("Pairing QR code")
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(localOnly ? "Open the address below on this Mac and enter this code." : "On the same network, scan or enter this code.")
                            .font(.callout.weight(.medium))
                        Text(code).font(.system(size: 26, weight: .semibold, design: .monospaced)).tracking(2)
                            .textSelection(.enabled)
                        HStack(spacing: 4) { Text("Expires in"); Text(driver.expiry, style: .timer) }
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                Button("Get a new pairing code", action: driver.invite)
            }
            HStack {
                Text(driver.url).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                Spacer()
                Button(copied ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(driver.url, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                }.controlSize(.small).help("Copy address")
            }
            Button { certificate.toggle() } label: {
                Label("Check certificate", systemImage: "lock.shield")
            }
            .buttonStyle(.link).font(.callout)
            .popover(isPresented: $certificate) {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Verify this Mac").font(.headline)
                    Text("Open Box uses a self-signed certificate. Pair only if the browser’s SHA-256 fingerprint matches this one.")
                    Text(driver.fingerprint).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }.padding().frame(width: 310).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14).background(.background, in: RoundedRectangle(cornerRadius: 12))
    }

    private func qr(_ value: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(value.utf8)
        filter.correctionLevel = "M"
        guard let image = filter.outputImage?.transformed(by: .init(scaleX: 6, y: 6)),
              let cg = CIContext().createCGImage(image, from: image.extent) else { return nil }
        return NSImage(cgImage: cg, size: .zero)
    }
}
