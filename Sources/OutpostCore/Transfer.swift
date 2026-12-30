import Foundation

public struct Plan: Identifiable, Sendable {
    public let id = UUID()
    public let source: Source
    public let selection: [Path]
    public let device: Device
    public let destination: Destination
    public let files: [File]
    public let conflicts: Set<Path>
    public let available: Int64
    public let total: Int64
    public let required: Int64
    public var ready: Bool { required <= available && conflicts.count < files.count }

    public init(source: Source, selection: [Path], storage: any Storage, destination: Destination) throws {
        self.source = source
        self.selection = selection
        self.device = storage.device
        self.destination = destination
        files = try source.files(selection)
        available = try storage.available(destination)
        var skipped = Set<Path>()
        var bytes: Int64 = 0
        var needed: Int64 = 0
        for file in files {
            try Task.checkCancellation()
            let (sum, overflow) = bytes.addingReportingOverflow(file.size)
            guard !overflow else { throw Problem.space }
            bytes = sum
            if try storage.conflict(destination, file.path) { skipped.insert(file.path) }
            else { needed += file.size }
        }
        conflicts = skipped
        total = bytes
        required = needed
    }

    public enum Event: Sendable {
        case started(File, Int64)
        case sent(Int64)
        case skipped(Path)
        case verified(File)
    }

    public func execute(storage: any Storage, report: @escaping @Sendable (Event) -> Void) throws {
        try Task.checkCancellation()
        guard storage.device == device else { throw Problem.disconnected }
        guard try source.files(selection) == files else { throw Problem.source }
        guard required <= available, try storage.available(destination) >= required else { throw Problem.space }
        var completed: Int64 = 0
        for file in files {
            try Task.checkCancellation()
            try source.check()
            if try conflicts.contains(file.path) || storage.conflict(destination, file.path) {
                report(.skipped(file.path))
                continue
            }
            report(.started(file, completed))
            do {
                try storage.copy(destination, file, from: source) { report(.sent($0)) }
            } catch Problem.conflict {
                report(.skipped(file.path))
                continue
            }
            completed += file.size
            report(.verified(file))
        }
    }
}
