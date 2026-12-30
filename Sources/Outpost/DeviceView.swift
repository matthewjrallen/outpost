import SwiftUI
import OutpostCore

struct DeviceView: View {
    let model: Model
    let device: Device
    @LocalState private var volumes: [String] = []
    @LocalState private var current: Destination?
    @LocalState private var folders: [String] = []
    @LocalState private var message = ""
    @Environment(\.dismiss) private var dismiss
    @LocalState private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(device.name).font(.title2)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Group {
                if let current {
                    Text(current.label).font(.headline)

                    HStack {
                        Button("Up", systemImage: "chevron.up") {
                            let parts = current.path.parts
                            if parts.count <= (parts.first == "emulated" ? 2 : 1) { load(nil) }
                            else { load(Path(parts: Array(parts.dropLast()))) }
                        }

                        Spacer()
                        Button("Use This Folder") { model.remember(current, for: device); dismiss() }
                            .buttonStyle(.borderedProminent)
                    }.disabled(busy)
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
            }
        }
        .padding().frame(width: 460, height: 380)
        .task { load(nil) }
    }

    private func load(_ path: Path?) {
        guard !busy else { return }
        busy = true
        message = "Reading storage…"
        Task {
            defer { busy = false }
            do {
                let android = try model.android(device)
                if let path {
                    let (destination, items) = try await Task.detached {
                        let location = try android.folder(path)
                        return (location, try android.directories(location))
                    }.value
                    current = destination
                    folders = items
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
