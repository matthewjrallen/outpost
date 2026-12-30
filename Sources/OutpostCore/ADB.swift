import Foundation
import Darwin

public protocol Transport: Sendable {
    func run(_ arguments: [String]) throws -> String
}

public struct ADB: Transport {
    public let executable: String
    let log: @Sendable (String) -> Void

    public init(_ executable: String, log: @escaping @Sendable (String) -> Void = { _ in }) {
        self.executable = executable
        self.log = log
    }

    public static func locate(_ custom: String = "", environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        let sdk = ["ANDROID_HOME", "ANDROID_SDK_ROOT"].compactMap { environment[$0] }.map { $0 + "/platform-tools/adb" }
        let candidates = sdk + ["/opt/homebrew/bin/adb", "/usr/local/bin/adb",
                                NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb"]
        return (custom.isEmpty ? candidates : [custom]).first {
            $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0)
                && !FileManager.default.isDirectory(atPath: $0)
        }
    }

    public func run(_ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin"]
        let pipes = [Pipe(), Pipe()]
        process.standardOutput = pipes[0]
        process.standardError = pipes[1]
        process.standardInput = FileHandle.nullDevice
        var readers = pipes.map { pollfd(fd: $0.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0) }
        try Task.checkCancellation()
        do { try process.run() } catch { throw Problem.missing }
        defer {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
            withExtendedLifetime(pipes) {}
        }

        // ADB can be silent throughout a large push when its output isn't a TTY.
        let push = arguments.dropFirst(2).first == "push"
        let deadline = ProcessInfo.processInfo.systemUptime + (push ? 7200 : 30)
        var replies = [Data(), Data()]
        var buffer = [UInt8](repeating: 0, count: 65536)
        while readers.contains(where: { $0.fd >= 0 }) || process.isRunning {
            try Task.checkCancellation()
            guard ProcessInfo.processInfo.systemUptime < deadline else { throw Problem.timeout }
            if poll(&readers, 2, 50) < 0 {
                if errno == EINTR { continue }
                throw Problem.command
            }
            for i in readers.indices where readers[i].revents != 0 {
                let count = read(readers[i].fd, &buffer, buffer.count)
                if count < 0 && errno == EINTR { continue }
                guard count >= 0 else { throw Problem.command }
                if count == 0 { readers[i].fd = -1 }
                replies[i].append(contentsOf: buffer.prefix(count))
                guard replies[i].count < 16 * 1024 * 1024 else { throw Problem.command }
            }
        }
        guard let output = String(data: replies[0], encoding: .utf8) else { throw Problem.command }
        let error = String(decoding: replies[1], as: UTF8.self)
        let status = process.terminationStatus
        if push || status != 0 || !error.isEmpty {
            log("ADB exit \(status)")
            if push && !output.isEmpty { log("stdout · " + Self.summary(output)) }
            if !error.isEmpty { log("stderr · " + Self.summary(error)) }
        }
        switch status {
        case 0: return output
        case 40: throw Problem.disconnected
        case 41: throw Problem.storage
        case 42: throw Problem.conflict
        case 43: throw Problem.verification
        case 44: throw Problem.finalisation
        case 45: throw Problem.space
        default:
            if error.localizedCaseInsensitiveContains("no space left") { throw Problem.space }
            if error.contains("offline") || error.contains("not found") || error.contains("closed") { throw Problem.disconnected }
            throw Problem.command
        }
    }

    // Only export known messages and counters. Arbitrary ADB lines can contain paths or serials.
    static func summary(_ text: String) -> String {
        for phrase in ["Function not implemented", "Operation not supported", "No space left on device", "Permission denied", "Operation not permitted",
                       "Read-only file system", "No such file or directory", "device offline",
                       "unauthorized", "not found", "closed", "failed to copy", "daemon started successfully"] {
            if text.localizedCaseInsensitiveContains(phrase) { return phrase }
        }
        if let range = text.range(of: #"[0-9]+ files? pushed, [0-9]+ skipped[. 0-9MB/s()bytesin]+"#, options: .regularExpression) {
            return String(text[range])
        }
        return "Unrecognised output withheld"
    }
}

private extension FileManager {
    func isDirectory(atPath path: String) -> Bool {
        var directory: ObjCBool = false
        return fileExists(atPath: path, isDirectory: &directory) && directory.boolValue
    }
}

public struct Device: Identifiable, Sendable, Hashable {
    public enum Status: String, Sendable {
        case connected = "Connected", unauthorised = "Unauthorised", offline = "Offline"
        case unavailable = "Communication failed"
    }
    public let id: String
    public let transport: String
    public var status: Status
    public var manufacturer = ""
    public var model = ""
    public var android = ""
    public var hardware = ""
    public var identity: String { [id, hardware, manufacturer, model].joined(separator: "|") }
    public var name: String {
        let label = [manufacturer, model].filter { !$0.isEmpty }.joined(separator: " ")
        return label.isEmpty ? "Android handheld" : label
    }
}

public struct Discovery: Sendable {
    let transport: any Transport
    public init(_ transport: any Transport) { self.transport = transport }

    public func devices() throws -> [Device] {
        let list = try transport.run(["devices", "-l"])
        guard list.contains("List of devices attached") else { throw Problem.command }
        var devices: [Device] = []
        for line in list.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 2, !fields[0].contains(":"), !fields[0].hasPrefix("emulator-"),
                  !fields[0].contains("_adb-tls-"),
                  let token = fields.first(where: { $0.hasPrefix("transport_id:") }) else { continue }
            let number = String(token.dropFirst("transport_id:".count))
            guard let value = UInt64(number), value > 0 else { continue }
            // Some macOS ADB backends omit the USB path in the listing.
            if !fields.contains(where: { $0.hasPrefix("usb:") }), fields[1] == "device" {
                let path = try? transport.run(["-t", number, "get-devpath"])
                if path?.hasPrefix("usb:") != true {
                    let serial = try? transport.run(["-d", "get-serialno"])
                    guard serial?.trimmingCharacters(in: .newlines) == String(fields[0]) else { continue }
                }
            }
            let status: Device.Status
            switch fields[1] {
            case "device": status = .connected
            case "unauthorized": status = .unauthorised
            case "offline": status = .offline
            default: status = .unavailable
            }
            var device = Device(id: String(fields[0]), transport: number, status: status)
            if status == .connected {
                let command = ["ro.serialno", "ro.product.manufacturer", "ro.product.model", "ro.build.version.release"]
                    .map { "getprop " + $0 }.joined(separator: "; ")
                do {
                    let answer = try transport.run(["-t", number, "shell", "-T", "-n", command])
                    let values = answer.components(separatedBy: "\n")
                    guard values.count >= 4 else {
                        throw Problem.disconnected
                    }
                    device.hardware = values[0]
                    device.manufacturer = values[1]
                    device.model = values[2]
                    device.android = values[3]
                } catch {
                    device.status = .unavailable
                }
            }
            if device.model == device.id { device.model = "" }
            if device.manufacturer == device.id { device.manufacturer = "" }
            devices.append(device)
        }
        return devices
    }
}

func quote(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
}
