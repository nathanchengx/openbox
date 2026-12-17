import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

private let orange = Color(red: 1, green: 0.35, blue: 0.07)

struct DriverView: View {
    @ObservedObject var driver: Driver
    @State private var certificate = false
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 9) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 42, height: 42)
                Text("Obox Driver").font(.system(size: 21, weight: .semibold))
                Spacer()
                Circle().fill(driver.sharing ? .green : .secondary).frame(width: 8, height: 8)
                Text(driver.paired ? "Paired" : driver.sharing ? "Sharing" : "Off")
                    .font(.callout.weight(.medium)).foregroundStyle(.secondary)
            }
            if driver.sharing { sharingPanel }
            else {
                Text(driver.address == .loopback ? "Choose a network to connect from another device." : "Connect a browser on your network to this Mac.")
                    .font(.body).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Label("Workspace", systemImage: "folder")
                    Spacer()
                    Button(action: driver.chooseFolder) {
                        HStack {
                            Text(driver.workspace.lastPathComponent).lineLimit(1).truncationMode(.middle)
                            Image(systemName: "chevron.up.chevron.down").font(.caption)
                        }
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                        .disabled(driver.sharing || driver.starting).help(driver.workspace.path)
                }
                if !driver.sharing {
                    Divider()
                    HStack {
                        Label("Network", systemImage: "network")
                        Spacer()
                        Menu {
                            ForEach(driver.choices, id: \.ip) { choice in
                                Button(choice == .loopback ? "This Mac only" : choice.ip) { driver.address = choice }
                            }
                        } label: {
                            Text(driver.address == .loopback ? "This Mac only" : driver.address.ip)
                        }.fixedSize().disabled(driver.starting)
                    }
                }
                if driver.address.usesSharedRange && !driver.sharing {
                    Text("Shared network address. Only share on a private network you trust.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Divider()
                HStack {
                    Label("Agents", systemImage: "terminal")
                    Spacer()
                    Menu {
                        Button("Installed agents") { driver.mode = .installed }
                        Button("Codex + local Ollama model…", action: driver.findModels)
                            .disabled(!driver.agents.contains("codex"))
                        Button("Desktop only") { driver.mode = .desktop }
                    } label: {
                        Text(driver.checkingModels ? "Checking…" : driver.modeLabel)
                    }
                    .fixedSize().disabled(driver.sharing || driver.starting || driver.checkingModels)
                    .popover(isPresented: $driver.pickingModel) {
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
                }
                if let model = driver.mode.model {
                    Text(model).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Divider()
                Toggle(isOn: Binding(get: { driver.screen }, set: { driver.setAccess(screen: $0, control: false) })) {
                    HStack { Label("Share screen", systemImage: "display"); Spacer() }
                }
                if driver.screen {
                    Toggle(isOn: Binding(get: { driver.control }, set: { driver.setAccess(screen: true, control: $0) })) {
                        HStack { Label(driver.mode == .desktop ? "Allow browser control" : "Allow browser and agent control", systemImage: "cursorarrow"); Spacer() }
                    }
                }
            }.toggleStyle(.switch).controlSize(.small).padding(15)
                .background(.background, in: RoundedRectangle(cornerRadius: 14))
            if driver.agents.isEmpty && driver.mode != .desktop {
                HStack {
                    Text("Install and sign in to").foregroundStyle(.secondary)
                    Link("Codex", destination: URL(string: "https://developers.openai.com/codex/cli/")!)
                    Text("or")
                    Link("Claude Code", destination: URL(string: "https://code.claude.com/docs/en/overview")!)
                }
            }
            Text(driver.mode == .desktop ?
                 "Chat is off. Pair only a trusted browser. With control enabled, it can click and type anywhere on this Mac." :
                 driver.control ?
                 "Control includes clicking and typing anywhere on this Mac. Agents can send screenshots to their AI provider." :
                 "Pair only a trusted browser. It can run agents as you. An agent may access files outside the workspace.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let error = driver.error {
                Text(error).foregroundStyle(.red).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if driver.running { Button("Stop task", action: driver.stopTask).controlSize(.large) }
                Button {
                    if driver.sharing { driver.stop() } else { driver.start() }
                } label: {
                    Text(driver.starting ? "Starting…" : driver.sharing ? "Stop sharing" : "Start sharing")
                        .font(.body.bold()).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent).tint(driver.sharing ? .red : orange)
                .controlSize(.large).disabled(driver.starting || driver.checkingModels || (!driver.sharing && driver.mode == .desktop && !driver.screen))
            }
            HStack {
                Toggle("Open at login", isOn: Binding(get: { driver.login }, set: driver.setLogin))
                Spacer()
                Button("Quit Obox") { NSApp.terminate(nil) }.buttonStyle(.plain)
            }.foregroundStyle(.secondary).font(.callout)
        }
        .padding(22).frame(width: 405)
    }

    private var sharingPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(driver.url).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(driver.url, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc") }.help("Copy address")
                Button { certificate.toggle() } label: { Image(systemName: "lock.shield") }
                    .help("Verify HTTPS fingerprint").popover(isPresented: $certificate) {
                        VStack(alignment: .leading, spacing: 9) {
                            Text("Verify this Mac").font(.headline)
                            Text("Obox uses a self-signed certificate. Compare its SHA-256 fingerprint in your browser before pairing.")
                            Text(driver.fingerprint).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        }.padding().frame(width: 310).fixedSize(horizontal: false, vertical: true)
                    }
            }.buttonStyle(.plain)
            if driver.paired {
                Label(driver.running ? "Agent working" : "Browser connected", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                if driver.screen {
                    Button("Hide this window to resume screen sharing", action: driver.hidePanel).buttonStyle(.link)
                }
            } else if let code = driver.code {
                HStack(spacing: 14) {
                    if let image = qr("\(driver.url)/#\(code)") {
                        Image(nsImage: image).interpolation(.none).resizable().frame(width: 105, height: 105)
                            .padding(8).background(.white, in: RoundedRectangle(cornerRadius: 10))
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Scan or enter code").font(.headline)
                        Text(code).font(.system(size: 26, weight: .semibold, design: .monospaced)).tracking(2)
                        HStack(spacing: 4) { Text("Expires in"); Text(driver.expiry, style: .timer) }
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Check certificate") { certificate = true }.buttonStyle(.link)
                    }
                }
            } else {
                Button("Get a new pairing code", action: driver.invite)
            }
        }.padding(14).background(.background, in: RoundedRectangle(cornerRadius: 14))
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
