import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

private let orange = Color(red: 0.83, green: 0.28, blue: 0.04)

struct DriverView: View {
    @ObservedObject var driver: Driver
    @State private var pickingNetwork = false
    @State private var certificate = false
    @State private var copied = false

    private var locked: Bool { driver.sharing || driver.starting }
    private var localOnly: Bool { driver.address == .loopback }

    private var status: String {
        if driver.running { return "Obox working" }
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

            VStack(alignment: .leading, spacing: 15) {
                if !driver.sharing {
                    agentChooser
                    Divider()
                }
                screenSharing
                computerUse
                localNetwork
            }
            .padding(16)
            .background(.background, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.13)))

            if driver.reopening {
                Text("Reopening Open Box Driver…").font(.callout)
            } else if driver.needsControlPermission {
                Text(driver.sharing ? "Allow Accessibility in System Settings. If access is still pending, restart the Driver and pair again." : "Allow Accessibility in System Settings within two minutes. The Driver will reopen automatically.")
                    .font(.callout)
                Button(driver.sharing ? "Restart Driver and disconnect" : "Restart Driver", action: driver.restartForPermission)
                    .buttonStyle(.link).disabled(driver.starting)
            } else if driver.needsScreenPermission {
                Text("Allow Screen Recording in System Settings. Choose Quit & Reopen if macOS asks.")
                    .font(.callout)
                Button("Restart Driver", action: driver.restartForPermission).buttonStyle(.link)
            } else if let agent = driver.mode.defaultAgent, !driver.agents.contains(agent) {
                if agent == "codex" {
                    Text("To message Obox, install [Codex CLI](https://developers.openai.com/codex/cli/) and sign in on this Mac, or choose another agent. For screen access without AI, choose Desktop only.").font(.callout)
                } else {
                    Text("To message Obox, install [Claude Code](https://code.claude.com/docs/en/overview) and sign in on this Mac, or choose another agent. For screen access without AI, choose Desktop only.").font(.callout)
                }
            }

            if let error = driver.error {
                Text(error).foregroundStyle(.red).font(.callout)
            }
            Text(trust).font(.callout).foregroundStyle(.secondary)
            actions
        }
        .disabled(driver.reopening)
        .padding(20).frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var introduction: String {
        let bundle = Bundle.main.bundleURL
        if bundle.pathExtension == "app",
           (try? bundle.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true {
            return "You opened a read-only copy. Quit from the menu bar, drag Open Box Driver to Applications and open it there before granting permissions."
        }
        if driver.choices.isEmpty {
            return "Connect to private Wi-Fi or Ethernet to pair another device."
        }
        if localOnly { return "Allow Local network to pair a phone or laptop." }
        if driver.address.usesSharedRange {
            return "This address uses a shared range. Only share on a private network you trust."
        }
        return "Pair a browser on your network with this Mac."
    }

    private var localNetwork: some View {
        let available = !driver.choices.isEmpty
        let detail = localOnly ? (available ? "This Mac only" : "No private network")
            : (driver.paired ? "Connected · " : "") + driver.address.ip
        let action: String? = localOnly && available && !driver.sharing ? "Allow" : nil
        return permission("Local network", detail: detail, allowed: !localOnly, action: action) {
            if let choice = driver.singlePrivateNetwork {
                driver.allowLocalNetwork(choice)
            } else {
                pickingNetwork = true
            }
        }
        .popover(isPresented: $pickingNetwork) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Choose a trusted network").font(.headline)
                Text("Devices on this network can pair after you start sharing. Avoid public Wi-Fi.")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(driver.choices, id: \.ip) { choice in
                    Button(choice.usesSharedRange ? "\(choice.ip) · Shared address" : choice.ip) {
                        pickingNetwork = false
                        driver.allowLocalNetwork(choice)
                    }
                }
                Button("Cancel") { pickingNetwork = false }.buttonStyle(.link)
            }
            .padding().frame(width: 280).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var agentChooser: some View {
        HStack {
            Text("Agent").fontWeight(.medium)
            Spacer()
            Menu {
                Button("Codex") { driver.mode = .codex }
                Button("Claude Code") { driver.mode = .claude }
                Button("Codex + local Ollama model…", action: driver.findModels)
                    .disabled(!driver.agents.contains("codex"))
                Divider()
                Button("Desktop only") { driver.mode = .desktop }
            } label: {
                Text(driver.checkingModels ? "Checking…" : driver.mode.model ?? driver.modeLabel)
                    .lineLimit(1).truncationMode(.middle)
            }
            .frame(width: 154)
            .disabled(locked || driver.checkingModels)
            .popover(isPresented: $driver.pickingModel) { modelPicker }
        }
    }

    private func permission(_ title: String, detail: String, allowed: Bool,
                            action: String?, perform: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if allowed {
                Text("Allowed")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Color(red: 0.01, green: 0.14, blue: 0.06))
                    .padding(.horizontal, 10).frame(height: 26)
                    .background(Color(red: 0.22, green: 1, blue: 0.39), in: Capsule())
                    .fixedSize()
            } else if let action {
                Button(action, action: perform)
                    .buttonStyle(PermissionButtonStyle())
                    .accessibilityLabel(action + " " + title.lowercased())
                    .disabled(driver.starting)
            }
        }
    }

    private var computerUse: some View {
        let waiting = driver.needsControlPermission
        return permission("Mouse and keyboard", detail: waiting ? "Waiting for Accessibility" : "Mac app control",
                          allowed: driver.control, action: waiting ? "Cancel" : "Allow") {
            driver.setControl(!waiting)
            if driver.needsControlPermission { driver.showControlSettings() }
        }
    }

    private var screenSharing: some View {
        let detail = driver.sharing ? (driver.paired ? "Sharing" : "Waiting to pair") : "Screen Recording"
        return permission("Screen sharing", detail: detail,
                          allowed: driver.screenAllowed, action: driver.screenAllowed ? nil : "Allow") {
            if driver.needsScreenPermission {
                driver.showScreenSettings()
            } else {
                driver.requestScreenPermission()
            }
        }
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
            return "Your browser and agents can control Mac apps. Agents can open websites and may send screenshots to their provider."
        }
        return "Your paired browser can see your screen. Agents run as you and can access your files."
    }

    private var actions: some View {
        HStack {
            if driver.running { Button("Stop task", action: driver.stopTask) }
            Button {
                if driver.sharing { driver.stop() } else { driver.start() }
            } label: {
                Text(driver.starting ? "Starting…" : driver.sharing ? "Stop sharing" : localOnly ? "Start sharing on this Mac" : "Start sharing")
                    .font(.body.bold()).frame(maxWidth: .infinity).padding(.vertical, 5)
            }
            .buttonStyle(.borderedProminent).tint(driver.sharing ? .red : orange)
            .disabled(driver.starting || driver.checkingModels || (!driver.sharing && driver.needsControlPermission))
        }.controlSize(.large)
    }

    private var pairing: some View {
        VStack(alignment: .leading, spacing: 12) {
            if driver.paired {
                Button(driver.control ? "Hide settings to enable control" : "Hide this window", action: driver.hidePanel)
                    .buttonStyle(.link)
            } else if let pending = driver.pending {
                if pending.approved {
                    Text("Waiting for your browser…").font(.headline)
                } else {
                    Text("Pair with \(pending.peer)?").font(.headline)
                    Text("Approve only if your browser shows these digits.").font(.callout)
                    HStack {
                        Text(pending.digits)
                            .font(.system(size: 26, weight: .semibold, design: .monospaced)).tracking(2)
                        Spacer()
                        Button("Deny") { driver.deny(pending.id) }
                        Button("Approve") { driver.approve(pending.id) }
                            .buttonStyle(.borderedProminent).tint(orange)
                    }
                }
                HStack(spacing: 4) { Text("Expires in"); Text(driver.expiry, style: .timer) }
                    .font(.caption).foregroundStyle(.secondary)
            } else if let code = driver.code {
                HStack(spacing: 14) {
                    if !localOnly, let image = qr(driver.numericURL) {
                        Image(nsImage: image).interpolation(.none).resizable().frame(width: 108, height: 108)
                            .padding(8).background(.white, in: RoundedRectangle(cornerRadius: 10))
                            .accessibilityLabel("QR code for the direct IP address")
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(localOnly ? "Open the address below. Check the certificate, then enter this code." : "Scan to open. Check the certificate, then enter this code.")
                            .font(.callout.weight(.medium))
                        Text(code).font(.system(size: 26, weight: .semibold, design: .monospaced)).tracking(2)
                            .textSelection(.enabled)
                        HStack(spacing: 4) { Text("Expires in"); Text(driver.expiry, style: .timer) }
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("Sharing ended.").font(.callout)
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
            .onChange(of: driver.url) { _, _ in copied = false }
            if !localOnly, driver.url != driver.numericURL, driver.code != nil {
                Text("Or use \(driver.numericURL)").font(.caption).foregroundStyle(.secondary)
                    .textSelection(.enabled)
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


private struct PermissionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .frame(minWidth: 62, minHeight: 28)
            .background(.primary.opacity(configuration.isPressed ? 0.22 : 0.11), in: Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(0.22)))
            .contentShape(Capsule())
    }
}
