import SwiftUI
import OutpostCore

enum Page: Hashable {
    case library, device(String), queue, history
}

struct Job: Identifiable {
    let plan: Plan
    var id: UUID { plan.id }
    var current: File?
    var completed: Int64 = 0
    var sent: Int64 = 0
    var skipped: Set<Path> = []
    var verified: [Path] = []
    var started: Date?
    var result: String?
    var retry = false
}

@MainActor @Observable
final class Model {
    var page: Page? = .library
    var source: Source?
    var folder = Path.root
    var entries: [Entry] = []
    var selection = Set<Path>()
    var sourceStatus = "Choose a ROM folder"
    var devices: [Device] = []
    var adbStatus = "Checking for ADB…"
    var adbPath = UserDefaults.standard.string(forKey: "adbPath") ?? ""
    var destinations: [String: Destination] = [:]
    var review: Plan?
    var preparing = false
    var queue: [Job] = []
    var history: [Job] = []
    var paused = false
    var error: String?
    private var worker: Task<Void, Error>?
    private var scan: Task<Void, Never>?
    private let defaults = UserDefaults.standard

    init() {
        if let data = defaults.data(forKey: "source") {
            source = try? JSONDecoder().decode(Source.self, from: data)
        }
        if let data = defaults.data(forKey: "destinations") {
            destinations = (try? JSONDecoder().decode([String: Destination].self, from: data)) ?? [:]
        }
    }

    var connected: [Device] { devices.filter { $0.status == .connected } }

    func android(_ device: Device) throws -> Android {
        guard adbStatus.hasPrefix("/") else { throw Problem.missing }
        return Android(device: device, transport: ADB(adbStatus))
    }

    func chooseSource() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Choose ROM Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                let selected = try await Task.detached { try Source(url) }.value
                source = selected
                defaults.set(try JSONEncoder().encode(selected), forKey: "source")
                browse(.root)
                page = .library
            } catch { self.error = error.localizedDescription }
        }
    }

    func chooseADB() {
        let panel = NSOpenPanel()
        panel.prompt = "Choose ADB"
        guard panel.runModal() == .OK, let path = panel.url?.path else { return }
        setADB(path)
    }

    func setADB(_ path: String) {
        adbPath = path
        defaults.set(path, forKey: "adbPath")
        devices = []
        adbStatus = "Checking for ADB…"
    }

    func browse(_ path: Path) {
        folder = path
        selection = []
        entries = []
        scan?.cancel()
        guard let source else { return }
        scan = Task {
            do {
                let items = try await Task.detached { try source.entries(path) }.value
                guard !Task.isCancelled else { return }
                entries = items
                sourceStatus = "Connected"
            } catch {
                guard !Task.isCancelled else { return }
                entries = []
                sourceStatus = error.localizedDescription
            }
        }
    }

    func monitor() async {
        browse(folder)
        while !Task.isCancelled {
            if let source {
                let online = await Task.detached { (try? source.check()) != nil }.value
                guard self.source == source else { continue }
                if !online {
                    scan?.cancel()
                    sourceStatus = Problem.source.rawValue
                    entries = []
                    selection = []
                } else if sourceStatus != "Connected" { browse(folder) }
            }
            let custom = adbPath
            do {
                let (path, found) = try await Task.detached {
                    guard let path = ADB.locate(custom) else { throw Problem.missing }
                    return (path, try Discovery(ADB(path)).devices())
                }.value
                if adbPath == custom {
                    adbStatus = path
                    devices = found
                }
            } catch {
                if adbPath == custom {
                    adbStatus = error.localizedDescription
                    devices = []
                }
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    func remember(_ destination: Destination, for device: Device) {
        destinations[device.identity] = destination
        defaults.set(try? JSONEncoder().encode(destinations), forKey: "destinations")
    }

    func prepare(_ device: Device, retry: Plan? = nil) {
        guard !preparing, let source = retry?.source ?? source,
              let destination = retry?.destination ?? destinations[device.identity] else { return }
        let paths = retry?.selection ?? selection.sorted { $0.text < $1.text }
        preparing = true
        Task {
            defer { preparing = false }
            do {
                let storage = try android(device)
                review = try await Task.detached {
                    try Plan(source: source, selection: paths, storage: storage, destination: destination)
                }.value
            } catch { self.error = error.localizedDescription }
        }
    }

    func enqueue(_ plan: Plan) {
        review = nil
        page = .queue
        queue.append(Job(plan: plan))
        if queue.count == 1 && !paused { start() }
    }

    func cancel(_ id: UUID) {
        if queue.first?.id == id && !paused { worker?.cancel() }
        else if let index = queue.firstIndex(where: { $0.id == id }) {
            var job = queue.remove(at: index)
            job.result = "Cancelled before copying"
            job.retry = true
            history.insert(job, at: 0)
            if queue.isEmpty { paused = false }
        }
    }

    func start() {
        guard let plan = queue.first?.plan else { return }
        paused = false
        Task {
            do {
                let storage = try android(plan.device)
                let (events, stream) = AsyncStream<Plan.Event>.makeStream()
                let task = Task.detached {
                    defer { stream.finish() }
                    try plan.execute(storage: storage) { stream.yield($0) }
                }
                worker = task
                for await event in events {
                    switch event {
                    case let .started(file, completed):
                        queue[0].current = file
                        queue[0].completed = completed
                        queue[0].sent = 0
                        if queue[0].started == nil { queue[0].started = Date() }
                    case .sent(let bytes): queue[0].sent = bytes
                    case .skipped(let path): queue[0].skipped.insert(path)
                    case .verified(let file): queue[0].verified.append(file.path)
                    }
                }
                try await task.value
                queue[0].result = "Finished"
            } catch {
                queue[0].retry = true
                queue[0].result = error is CancellationError ? "Cancelled" : error.localizedDescription
            }
            worker = nil
            let finished = queue.removeFirst()
            history.insert(finished, at: 0)
            if queue.isEmpty { page = .history }
            else if finished.retry { paused = true }
            else { start() }
        }
    }
}
