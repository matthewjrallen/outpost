import Foundation
import Darwin

public enum Problem: String, LocalizedError, Sendable {
    case source = "The source is unavailable or has changed. Reconnect or relink the folder."
    case unsafe = "Unsafe path, symbolic link or unsupported filename."
    case missing = "ADB unavailable. Install Android Platform Tools or choose the adb executable."
    case disconnected = "The handheld disconnected or its identity changed."
    case storage = "Storage unavailable, inaccessible or changed."
    case space = "There is insufficient free space on the handheld."
    case conflict = "A file or folder already exists at this path."
    case verification = "File size verification failed."
    case finalisation = "This storage cannot safely finalise a file without overwriting existing data."
    case timeout = "ADB stopped responding."
    case command = "ADB communication failed. Check USB debugging and storage permissions."
    public var errorDescription: String? { rawValue }
}

public struct Path: Hashable, Sendable, Codable {
    public let parts: [String]
    public var text: String { parts.joined(separator: "/") }
    public var name: String { parts.last ?? "" }
    public static let root = Path(parts: [])

    public init(parts: [String]) { self.parts = parts }

    public static func valid(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/")
            && !name.contains("\\") && !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            && name.utf8.count <= 255
    }

    public func check() throws {
        guard parts.allSatisfy(Self.valid), text.utf8.count < 4096 else { throw Problem.unsafe }
    }

    public func child(_ name: String) -> Path { Path(parts: parts + [name]) }

    public static func excluded(_ name: String) -> Bool {
        let lower = name.lowercased()
        let ignored = [".ds_store", ".spotlight-v100", ".trashes", ".fseventsd", ".temporaryitems",
                       ".documentrevisions-v100", ".apdisk", ".localized", ".volumeicon.icns",
                       ".git", "saves", "savestates", "save states", "states", "config", "configs",
                       "emulators", "settings", "screenshots", "logs", "cache", "thumbnails", "thumbs.db"]
        let extensions = ["sav", "srm", "rtc", "state", "ss", "dsv", "mcr", "mcd", "cfg", "ini",
                          "log", "tmp", "bak", "plist", "json", "xml", "jpg", "jpeg", "png", "txt"]
        let ext = (lower as NSString).pathExtension
        return ignored.contains(lower) || lower.hasPrefix("._") || lower.hasPrefix(".outpost-")
            || extensions.contains(ext) || ext.hasPrefix("state")
    }
}

public struct Entry: Identifiable, Sendable {
    public let id: Path
    public let folder: Bool
    public let size: Int64?
}

public struct Source: Codable, Hashable, Sendable {
    public let location: String
    private let volume: String
    private let inode: UInt64

    public init(_ url: URL) throws {
        let url = url.standardizedFileURL
        location = url.path
        let info = try Self.inspect(location)
        guard info.st_mode & S_IFMT == S_IFDIR else { throw Problem.source }
        inode = info.st_ino
        guard let uuid = try url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString else {
            throw Problem.source
        }
        volume = uuid
    }

    private static func inspect(_ path: String) throws -> stat {
        var info = stat()
        guard lstat(path, &info) == 0 else { throw Problem.source }
        guard info.st_mode & S_IFMT != S_IFLNK else { throw Problem.unsafe }
        return info
    }

    public func check() throws {
        guard try Source(URL(fileURLWithPath: location)) == self else { throw Problem.source }
    }

    private func inspect(_ path: Path) throws -> stat {
        try path.check()
        try check()
        var current = location
        var info = try Self.inspect(current)
        let device = info.st_dev
        for name in path.parts {
            guard !Path.excluded(name) else { throw Problem.unsafe }
            current = (current as NSString).appendingPathComponent(name)
            info = try Self.inspect(current)
            guard info.st_dev == device else { throw Problem.unsafe }
        }
        return info
    }

    public func entries(_ folder: Path) throws -> [Entry] {
        guard try inspect(folder).st_mode & S_IFMT == S_IFDIR else { throw Problem.unsafe }
        let url = URL(fileURLWithPath: location).appendingPathComponent(folder.text)
        let names = try FileManager.default.contentsOfDirectory(atPath: url.path)
        let items = try names.compactMap { name -> Entry? in
            guard !Path.excluded(name), Path.valid(name) else { return nil }
            let path = folder.child(name)
            var info = stat()
            guard lstat(url.appendingPathComponent(name).path, &info) == 0 else { throw Problem.source }
            switch info.st_mode & S_IFMT {
            case S_IFDIR: return Entry(id: path, folder: true, size: nil)
            case S_IFREG: return Entry(id: path, folder: false, size: info.st_size)
            default: return nil
            }
        }
        try check()
        return items.sorted {
            if $0.folder != $1.folder { return $0.folder }
            return $0.id.name.localizedStandardCompare($1.id.name) == .orderedAscending
        }
    }

    public func files(_ selection: [Path]) throws -> [File] {
        var result: [File] = []
        var visited = Set<Path>()
        func visit(_ path: Path) throws {
            try Task.checkCancellation()
            guard path.parts.count < 256 else { throw Problem.unsafe }
            guard visited.insert(path).inserted else { return }
            let info = try inspect(path)
            switch info.st_mode & S_IFMT {
            case S_IFDIR:
                for entry in try entries(path) { try visit(entry.id) }
            case S_IFREG:
                result.append(File(path: path, info: info))
            default: throw Problem.unsafe
            }
        }
        for path in selection { try visit(path) }
        try check()
        return result
    }

    func open(_ file: File) throws -> FileHandle {
        try check()
        try file.path.check()
        // Pin each directory while opening the next component, rejecting symlink swaps.
        var fd = Darwin.open(location, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw Problem.source }
        for (index, name) in file.path.parts.enumerated() {
            let flags = O_RDONLY | O_NOFOLLOW | O_NONBLOCK
            let next = openat(fd, name, flags | (index == file.path.parts.count - 1 ? 0 : O_DIRECTORY))
            close(fd)
            guard next >= 0 else { throw Problem.source }
            fd = next
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try file.check(handle)
        try check()
        return handle
    }
}

public struct File: Identifiable, Equatable, Sendable {
    public let path: Path
    public var id: Path { path }
    public let size: Int64
    private let inode: UInt64
    private let modified: Int64
    private let nanos: Int

    init(path: Path, info: stat) {
        self.path = path
        size = info.st_size
        inode = info.st_ino
        modified = Int64(info.st_mtimespec.tv_sec)
        nanos = info.st_mtimespec.tv_nsec
    }

    func check(_ handle: FileHandle) throws {
        var info = stat()
        guard fstat(handle.fileDescriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              self == File(path: path, info: info) else { throw Problem.source }
    }
}
