import SwiftUI
import OutpostCore

typealias LocalState<Value> = SwiftUI.State<Value>
typealias Path = OutpostCore.Path

@main
struct OutpostApp: App {
    @LocalState private var model = Model()
    @LocalState private var updates = Updates()
    @AppStorage("appearance") private var appearance = "System"

    var scheme: ColorScheme? {
        switch appearance {
        case "Light": .light
        case "Dark": .dark
        default: nil
        }
    }

    var body: some Scene {
        Window("Outpost", id: "transfer") {
            MainView(model: model)
                .preferredColorScheme(scheme)
                .frame(minWidth: 500, minHeight: 430)
                .task { await model.monitor() }
        }
        .defaultSize(width: 560, height: 490)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Choose ROM…") { model.chooseSource() }.keyboardShortcut("o").disabled(model.busy)
            }
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updates.check() }.disabled(!updates.available)
            }
        }
        Settings {
            Preferences(model: model, updates: updates).preferredColorScheme(scheme)
        }
    }
}

struct MainView: View {
    @Bindable var model: Model

    @LocalState private var browsing = false
    @LocalState private var expanded = false

    @ViewBuilder private var transferButton: some View {
        let button = Button("Transfer ROM", systemImage: "arrow.up.circle.fill") { model.reviewing = true }
            .controlSize(.large).keyboardShortcut(.defaultAction).disabled(!model.ready)
        if #available(macOS 26, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.borderedProminent)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: model.source == nil ? "doc.badge.plus" : "doc.fill")
                            .font(.title).foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 4) {
                            if let source = model.source {
                                Text(source.url.lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle)
                                Text(ByteCountFormatter.string(fromByteCount: source.size, countStyle: .file))
                                Text(source.url.deletingLastPathComponent().path)
                                    .lineLimit(1).truncationMode(.middle).help(source.url.path)
                                    .font(.caption).foregroundStyle(.secondary)
                            } else {
                                Text("Drop a ROM here").font(.headline)
                                Text("One file from your Mac or external drive").foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Choose ROM…") { model.chooseSource() }
                    }.padding(.vertical, 5)
                } header: { Label("Source", systemImage: "internaldrive") }

                Section {
                    if model.devices.isEmpty {
                        Text(model.adbStatus.hasPrefix("/") ? "Connect a handheld via USB and enable USB debugging." : model.adbStatus)
                        SettingsLink { Text("ADB Setup…") }
                    } else {
                        Picker("Handheld", selection: $model.selection) {
                            Text("Select a device").tag("")
                            ForEach(model.devices, id: \.transport) { device in
                                Text("\(device.name) · USB \(device.transport) · \(device.status.rawValue)").tag(device.transport)
                            }
                        }
                        if let device = model.selected, device.status != .connected {
                            Text(device.status == .unauthorised ? "Unlock the handheld and approve USB debugging for this Mac." :
                                "Reconnect the USB cable and check USB debugging.")
                        }
                    }
                    HStack {
                        TextField("Folder", text: $model.directory, prompt: Text("/storage/emulated/0"))
                        Button("Browse…") { browsing = true }.disabled(model.selected?.status != .connected)
                    }
                } header: { Label("Destination", systemImage: "gamecontroller") }
            }
            .formStyle(.grouped).disabled(model.busy)
            .dropDestination(for: URL.self) { urls, _ in
                guard urls.count == 1, let url = urls.first, url.isFileURL, !model.busy else { return false }
                model.select(url)
                return true
            }
            Divider()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    if model.busy { ProgressView().controlSize(.small) }
                    Text(model.status).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if model.busy {
                        Button("Cancel") { model.cancel() }.keyboardShortcut(.cancelAction)
                    } else {
                        transferButton
                    }
                }
                DisclosureGroup("Transfer Details", isExpanded: $expanded) {
                    ScrollView {
                        Text(model.diagnostics).font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(height: 90)
                    Button("Copy Diagnostics", systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.diagnostics, forType: .string)
                    }
                }
            }.padding(20).background(.regularMaterial)
        }
        .sheet(isPresented: $browsing) {
            if let device = model.selected { DeviceView(model: model, device: device) }
            else { Button("Device disconnected — Close") { browsing = false }.padding() }
        }
        .alert("Copy this ROM?", isPresented: $model.reviewing) {
            Button("Cancel", role: .cancel) {}
            Button("Copy") { model.transfer() }
        } message: {
            Text("\(model.source?.url.lastPathComponent ?? "") → \(model.selected?.name ?? "") (USB \(model.selection))\n\(model.directory)\nExisting files will never be replaced.")
        }
    }
}
