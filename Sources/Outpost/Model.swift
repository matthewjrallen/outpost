import SwiftUI
import OutpostCore

@MainActor @Observable
final class Model {
    var source: Source?
    var devices: [Device] = []
    var selection = "" {
        didSet {
            if oldValue != selection {
                directory = selected.flatMap { destinations[$0.identity]?.label } ?? "/storage/emulated/0"
            }
        }
    }
    var selected: Device? { devices.first { $0.transport == selection } }
    var directory = "/storage/emulated/0" {
        didSet {
            if oldValue != directory && !busy && source != nil { status = "Review the destination before copying." }
        }
    }
    var adbStatus = "Checking for ADB…"
    var version = "Checking for ADB…"
    var status = "Choose one ROM to copy."
    var details = [String]()
    var busy: Bool { worker != nil }
    var ready: Bool { source != nil && selected?.status == .connected && !directory.isEmpty && !busy }
    var diagnostics: String {
        ([version] + (devices.isEmpty ? ["No USB device detected"] : devices.map { $0.name + " · " + $0.status.rawValue }) + details).joined(separator: "\n")
    }
    private var adbPath = UserDefaults.standard.string(forKey: "adbPath") ?? ""
    private var destinations: [String: Destination] = [:]
    private var worker: Task<Destination, Error>?
    private var sourceTask: Task<Void, Never>?
    private let defaults = UserDefaults.standard

    init() {
        if let data = defaults.data(forKey: "destinations") {
            destinations = (try? JSONDecoder().decode([String: Destination].self, from: data)) ?? [:]
        }
    }

    func chooseSource() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.prompt = "Choose ROM"
        if panel.runModal() == .OK, let url = panel.url { select(url) }
    }

    func select(_ url: URL) {
        guard !busy else { return }
        sourceTask?.cancel()
        source = nil
        status = "Checking file…"
        sourceTask = Task {
            let result = await Task.detached { try Source(url) }.result
            guard !Task.isCancelled else { return }
            do {
                source = try result.get()
                status = "The original will stay on your Mac or drive."
            } catch { status = error.localizedDescription }
        }
    }

    func chooseADB() {
        let panel = NSOpenPanel()
        panel.prompt = "Choose ADB"
        if panel.runModal() == .OK, let path = panel.url?.path { setADB(path) }
    }

    func setADB(_ path: String) {
        guard !busy else { return }
        adbPath = path
        defaults.set(path, forKey: "adbPath")
        devices = []
        selection = ""
        adbStatus = "Checking for ADB…"
        version = adbStatus
    }

    func monitor() async {
        while !Task.isCancelled {
            if !busy { await refresh() }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    private func refresh() async {
        let path = adbPath
        let result = await Task.detached {
            guard let executable = ADB.locate(path) else { throw Problem.missing }
            let adb = ADB(executable)
            let version = try adb.run(["version"]).components(separatedBy: "\n").first ?? ""
            return (executable, version, try Discovery(adb).devices())
        }.result
        guard !busy, path == adbPath, !Task.isCancelled else { return }
        do {
            let (executable, info, found) = try result.get()
            let previous = selected
            adbStatus = executable
            version = info
            devices = found
            if let previous {
                if selected?.identity != previous.identity { selection = "" }
            } else if found.count == 1 { selection = found[0].transport }
        } catch {
            devices = []
            selection = ""
            adbStatus = error.localizedDescription
            version = adbStatus
        }
    }

    func android(_ device: Device) throws -> Android {
        guard adbStatus.hasPrefix("/") else { throw Problem.missing }
        return Android(device: device, transport: ADB(adbStatus))
    }

    func remember(_ destination: Destination, for device: Device) {
        guard device == selected else { return }
        directory = destination.label
        destinations[device.identity] = destination
        defaults.set(try? JSONEncoder().encode(destinations), forKey: "destinations")
    }

    func cancel() {
        status = "Cancelling…"
        worker?.cancel()
    }

    private static func review(_ source: Source, device: Device, path: String, existing: Int64?) -> Android.Decision {
        guard !Task.isCancelled else { return .cancel }
        let alert = NSAlert()
        let name = source.url.lastPathComponent
        alert.informativeText = "\(device.name) (USB \(device.transport))\n\(path)\n"
        if let existing {
            alert.alertStyle = .warning
            alert.messageText = "Replace “\(name)”?"
            alert.informativeText += """

                A file with this name already exists.
                Existing file: \(existing.formatted()) bytes
                New file: \(source.size.formatted()) bytes

                Replacing the handheld’s copy cannot be undone.
                """
            alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
            let replace = alert.addButton(withTitle: "Replace")
            replace.keyEquivalent = ""
            replace.hasDestructiveAction = true
            return alert.runModal() == .alertSecondButtonReturn ? .replace : .cancel
        } else {
            alert.messageText = "Copy “\(name)”?"
            alert.informativeText += "\nThe original will stay on your Mac or drive."
            alert.addButton(withTitle: "Copy")
            alert.addButton(withTitle: "Cancel")
            return alert.runModal() == .alertFirstButtonReturn ? .copy : .cancel
        }
    }

    func transfer() {
        guard ready, let source, let device = selected else { return }
        let path = directory
        let executable = adbStatus
        details = []
        status = "Preparing transfer…"
        let log: @Sendable (String) -> Void = { [weak self] line in
            Task { @MainActor in
                self?.details.append(line)
                if line.hasSuffix("…"), self?.worker?.isCancelled == false { self?.status = line }
            }
        }
        let job = Task.detached {
            let android = Android(device: device, transport: ADB(executable, log: log))
            return try await android.copy(source, to: path, review: { existing in
                await Model.review(source, device: device, path: path, existing: existing)
            }, report: log)
        }
        worker = job
        Task {
            defer { worker = nil }
            do {
                remember(try await job.value, for: device)
                status = "ROM copied and verified by size."
            } catch is CancellationError {
                status = "Cancelled. Check the destination before retrying."
            } catch { status = error.localizedDescription }
            details.append(status)
        }
    }
}
