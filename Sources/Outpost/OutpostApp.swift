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
        Window("Outpost", id: "main") {
            MainView(model: model)
                .preferredColorScheme(scheme)
                .frame(minWidth: 740, minHeight: 460)
                .task { await model.monitor() }
        }
        .defaultSize(width: 990, height: 660)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Choose ROM Folder…") { model.chooseSource() }.keyboardShortcut("o")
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

    var body: some View {
        NavigationSplitView {
            List(selection: $model.page) {
                Section("Library") {
                    Label(model.source.map { ($0.location as NSString).lastPathComponent } ?? "ROM Folder",
                          systemImage: "folder").tag(Page.library)
                }
                Section("Devices") {
                    if model.devices.isEmpty {
                        Text("No USB devices").foregroundStyle(.secondary)
                    }
                    ForEach(model.devices) { device in
                        VStack(alignment: .leading) {
                            Label(device.name, systemImage: "gamecontroller")
                            Text(device.status.rawValue).font(.caption).foregroundStyle(.secondary)
                        }.tag(Page.device(device.id))
                    }
                    SettingsLink { Label("Device Setup", systemImage: "cable.connector") }
                }
                Section("Transfers") {
                    Label("Queue", systemImage: "arrow.up.arrow.down").badge(model.queue.count).tag(Page.queue)
                    Label("History", systemImage: "clock").tag(Page.history)
                }
            }.navigationSplitViewColumnWidth(min: 185, ideal: 220)
        } detail: {
            switch model.page {
            case .device(let id):
                if let device = model.devices.first(where: { $0.id == id }) {
                    DeviceView(model: model, device: device).id(device)
                } else {
                    ContentUnavailableView("Handheld Disconnected", systemImage: "cable.connector")
                }
            case .queue, .history:
                Activity(model: model, history: model.page == .history)
            default:
                Library(model: model)
            }
        }
        .sheet(item: $model.review) { plan in Review(model: model, plan: plan) }
        .alert("Outpost", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }
}

struct Library: View {
    @Bindable var model: Model

    var body: some View {
        VStack(alignment: .leading) {
            if let source = model.source {
                VStack(alignment: .leading, spacing: 6) {
                    Text(source.location).textSelection(.enabled)
                    Text(model.sourceStatus).foregroundStyle(.secondary)
                    HStack {
                        Button("Up", systemImage: "chevron.up") {
                            model.browse(Path(parts: Array(model.folder.parts.dropLast())))
                        }.disabled(model.folder.parts.isEmpty)
                        Text(model.folder.text).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if model.preparing { ProgressView().controlSize(.small) }
                        Menu("Review Transfer", systemImage: "arrow.right.circle") {
                            ForEach(model.connected) { device in
                                Button(device.name + " · " + device.id) { model.prepare(device) }
                                    .disabled(model.destinations[device.identity] == nil)
                            }
                        }.disabled(model.selection.isEmpty || model.preparing || model.connected.isEmpty)
                    }
                    if !model.selection.isEmpty && !model.connected.contains(where: { model.destinations[$0.identity] != nil }) {
                        Text("Connect a handheld and choose its destination in Devices.").foregroundStyle(.secondary)
                    }
                }.padding()
                List(model.entries, selection: $model.selection) { entry in
                    HStack {
                        Label(entry.id.name, systemImage: entry.folder ? "folder" : "doc")
                        Spacer()
                        if let size = entry.size { Text(bytes(size)).foregroundStyle(.secondary) }
                        if entry.folder {
                            Button("Open", systemImage: "chevron.right") { model.browse(entry.id) }
                                .labelStyle(.iconOnly).buttonStyle(.borderless)
                        }
                    }
                    .tag(entry.id)
                    .contextMenu {
                        if entry.folder { Button("Open Folder") { model.browse(entry.id) } }
                        Button("Select for Transfer") { model.selection = [entry.id] }
                    }
                }
                .overlay {
                    if model.entries.isEmpty && model.sourceStatus == "Connected" {
                        ContentUnavailableView("No Eligible Files", systemImage: "folder")
                    }
                }
            } else {
                ContentUnavailableView {
                    Label("Choose a ROM Folder", systemImage: "folder")
                } description: {
                    Text("Select a folder on this Mac or a mounted drive.")
                } actions: {
                    Button("Choose Folder…") { model.chooseSource() }
                }
            }
        }
        .navigationTitle("Library")
        .toolbar {
            Button("Choose ROM Folder", systemImage: "folder.badge.plus") { model.chooseSource() }
            Button("Refresh", systemImage: "arrow.clockwise") { model.browse(model.folder) }
                .disabled(model.source == nil)
        }
    }
}

func bytes(_ size: Int64) -> String { ByteCountFormatter.string(fromByteCount: size, countStyle: .file) }

struct Review: View {
    let model: Model
    let plan: Plan
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Review Transfer").font(.title2)
            Text(plan.device.name + " · " + plan.device.id).font(.headline)
            Text(plan.destination.label).textSelection(.enabled)
            Text("From " + plan.source.location)
            Text("Selected " + plan.selection.map(\.text).joined(separator: ", ")).lineLimit(3)
            Text("Storage must support hard links. Existing files are skipped.").foregroundStyle(.secondary)
            Text("\(plan.files.count) files · \(bytes(plan.total)) total · \(bytes(plan.required)) to copy · \(bytes(plan.available)) free")
            List(plan.files) { file in
                HStack {
                    Text(file.path.text)
                    Spacer()
                    Text(bytes(file.size))
                    if plan.conflicts.contains(file.path) { Text("Already exists · Skip").foregroundStyle(.orange) }
                }
            }
            if plan.required > plan.available { Text(Problem.space.rawValue).foregroundStyle(.red) }
            else if !plan.ready { Text("No files to copy.") }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(model.queue.isEmpty ? "Start Copy" : "Add to Queue") { model.enqueue(plan) }
                    .disabled(!plan.ready).keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 640, height: 510)
    }
}

struct Activity: View {
    let model: Model
    let history: Bool

    var body: some View {
        let jobs = history ? model.history : model.queue
        List(jobs) { job in
            VStack(alignment: .leading, spacing: 8) {
                Text(job.plan.device.name + " · " + job.plan.destination.label).font(.headline)
                if let result = job.result {
                    Text(result)
                    Text("\(job.verified.count) verified · \(job.skipped.count) skipped")
                    ForEach(job.skipped.sorted { $0.text < $1.text }, id: \.self) { path in
                        Text(path.text + " · Already exists")
                    }
                    if job.retry, let file = job.current { Text(file.path.text).foregroundStyle(.secondary) }
                    if job.retry, let device = model.connected.first(where: { $0.identity == job.plan.device.identity }) {
                        Button("Review Retry…") { model.prepare(device, retry: job.plan) }.disabled(model.preparing)
                    }
                } else {
                    if let file = job.current, let started = job.started {
                        let sent = job.completed + job.sent
                        let elapsed = Date().timeIntervalSince(started)
                        ProgressView(value: Double(job.sent), total: Double(max(1, file.size))) {
                            Text(file.path.text + " · " + bytes(job.sent) + " of " + bytes(file.size))
                        }
                        ProgressView(value: Double(sent), total: Double(max(1, job.plan.required))) {
                            Text("Overall · " + bytes(sent) + " of " + bytes(job.plan.required))
                        }
                        if elapsed > 2 && sent > 0 {
                            let speed = Double(sent) / elapsed
                            Text("\(bytes(Int64(speed)))/s · About \(Int(Double(job.plan.required - sent) / speed)) s remaining")
                        }
                    } else { Text("Waiting") }
                    Button("Cancel") { model.cancel(job.id) }
                }
            }.padding(.vertical, 8)
        }
        .overlay {
            if jobs.isEmpty {
                ContentUnavailableView(history ? "No Transfers This Session" : "Queue Empty", systemImage: "tray")
            }
        }
        .toolbar {
            if !history && model.paused {
                Button("Resume Queue", systemImage: "play.fill") { model.start() }
            }
        }
        .navigationTitle(history ? "Transfer History" : "Transfer Queue")
    }
}
