import SwiftUI
import OutpostCore

struct DeviceView: View {
    let model: Model
    let device: Device
    @LocalState private var volumes: [String] = []
    @LocalState private var current: Destination?
    @LocalState private var folders: [String] = []
    @LocalState private var free: Int64?
    @LocalState private var message = ""
    @LocalState private var creating = false
    @LocalState private var name = ""
    @LocalState private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(device.name).font(.title2)
            Text(device.id + " · " + device.status.rawValue).textSelection(.enabled)
            if device.status == .connected {
                Text(device.profile + " · Android " + device.android)
                if let saved = model.destinations[device.identity] {
                    Text("Destination " + saved.label).foregroundStyle(.secondary)
                }
                if let current {
                    Text(current.label).font(.headline)
                    if let free { Text(bytes(free) + " available") }
                    HStack {
                        Button("Up", systemImage: "chevron.up") {
                            let parts = current.path.parts
                            if parts.count <= (parts.first == "emulated" ? 2 : 1) { load(nil) }
                            else { load(Path(parts: Array(parts.dropLast()))) }
                        }
                        Button("New Folder…") { name = ""; creating = true }
                        Spacer()
                        Button("Use This Folder") { model.remember(current, for: device) }
                            .buttonStyle(.borderedProminent)
                    }.disabled(busy || free == nil)
                }
                if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
                List(current == nil ? volumes : folders, id: \.self) { item in
                    Button {
                        load(current?.path.child(item) ?? Path(parts: item.components(separatedBy: "/")))
                    } label: {
                        Label(item == "emulated/0" ? "Internal Storage" : item, systemImage: current == nil ? "externaldrive" : "folder")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain)
                }.disabled(busy)
            } else {
                Text(device.status == .unauthorised ? "Unlock the handheld and approve USB debugging for this Mac." :
                    "Reconnect the USB cable and check USB debugging.")
                SettingsLink { Text("Open Settings") }
                Spacer()
            }
        }
        .padding()
        .navigationTitle("Device Storage")
        .toolbar {
            Button("Refresh", systemImage: "arrow.clockwise") { load(current?.path) }
                .disabled(busy || device.status != .connected)
        }
        .task { if device.status == .connected { load(nil) } }
        .alert("New Folder", isPresented: $creating) {
            TextField("Folder name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Create") { load(current?.path, newFolder: name) }.disabled(!Path.valid(name))
        } message: { Text(current?.label ?? "") }
    }

    private func load(_ path: Path?, newFolder: String? = nil) {
        guard !busy else { return }
        busy = true
        message = "Reading storage…"
        let parent = current
        Task {
            defer { busy = false }
            do {
                let android = try model.android(device)
                if let path {
                    let (destination, items, capacity) = try await Task.detached {
                        if let parent, let newFolder { try android.create(parent, name: newFolder) }
                        let location = try android.folder(path)
                        return (location, try android.directories(location), try android.available(location))
                    }.value
                    current = destination
                    folders = items
                    free = capacity
                    message = ""
                } else {
                    volumes = try await Task.detached { try android.volumes() }.value
                    current = nil
                    message = volumes.isEmpty ? "No accessible storage found." : ""
                }
            } catch { message = error.localizedDescription }
        }
    }
}
