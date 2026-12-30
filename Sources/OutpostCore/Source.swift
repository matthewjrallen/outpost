import Foundation
import Darwin

public enum Problem: String, LocalizedError, Sendable {
    case source = "The source is unavailable or has changed. Choose the ROM again."
    case unsafe = "Unsafe path, symbolic link or unsupported filename."
    case missing = "ADB unavailable. Install Android Platform Tools or choose the adb executable."
    case disconnected = "The handheld disconnected or its identity changed."
    case storage = "Storage unavailable, inaccessible or changed."
    case space = "There is insufficient free space on the handheld."
    case conflict = "A file or folder already exists at this path."
    case verification = "File size verification failed."
    case unsupported = "No ROM sent. This storage cannot safely create the final file without risking an overwrite."
    case finalisation = "Storage rejected finalisation after the copy. Check the destination before retrying."
    case timeout = "ADB stopped responding."
    case command = "ADB communication failed. Check USB debugging and storage permissions."
    public var errorDescription: String? { rawValue }
}

public struct Path: Hashable, Sendable, Codable {
    public let parts: [String]
    public var text: String { parts.joined(separator: "/") }
    public var name: String { parts.last ?? "" }
    public init(directory: String) throws {
        guard directory.hasPrefix("/storage/") else { throw Problem.unsafe }
        var relative = String(directory.dropFirst(9))
        if relative.hasSuffix("/") { relative.removeLast() }
        self.init(parts: relative.components(separatedBy: "/"))
        try check()
    }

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

public struct Source: Equatable, Sendable {
    public let url: URL
    public let size: Int64
    private let volume: Int32
    private let inode: UInt64
    private let modified: Int
    private let nanos: Int

    public init(_ url: URL) throws {
        guard url.isFileURL, Path.valid(url.lastPathComponent), !Path.excluded(url.lastPathComponent),
              !url.lastPathComponent.hasPrefix(".") else { throw Problem.unsafe }
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size > 0, access(url.path, R_OK) == 0 else { throw Problem.source }
        self.url = url
        size = info.st_size
        volume = info.st_dev
        inode = info.st_ino
        modified = info.st_mtimespec.tv_sec
        nanos = info.st_mtimespec.tv_nsec
    }

    func check() throws {
        guard try Source(url) == self else { throw Problem.source }
    }
}
