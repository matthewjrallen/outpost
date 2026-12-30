import Foundation
import Darwin

public typealias Progress = @Sendable (Int64) -> Void

public protocol Transport: Sendable {
    func run(_ arguments: [String], input: FileHandle?, progress: Progress) throws -> String
}

public struct ADB: Transport {
    public let executable: String
    public init(_ executable: String) { self.executable = executable }

    public static func locate(_ custom: String = "") -> String? {
        let home = NSHomeDirectory()
        let candidates = ["/opt/homebrew/bin/adb", "/usr/local/bin/adb",
                          home + "/Library/Android/sdk/platform-tools/adb"]
        let paths = custom.isEmpty ? candidates : [custom]
        return paths.first {
            $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0)
                && !FileManager.default.isDirectory(atPath: $0)
        }
    }

    public func run(_ arguments: [String], input: FileHandle?, progress: Progress) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin"]
        let output = Pipe()
        let stdin = Pipe()
        process.standardOutput = output
        process.standardError = output
        process.standardInput = input == nil ? FileHandle.nullDevice : stdin
        let reader = output.fileHandleForReading.fileDescriptor
        let writer = stdin.fileHandleForWriting.fileDescriptor
        guard fcntl(reader, F_SETFL, O_NONBLOCK) == 0, fcntl(writer, F_SETFL, O_NONBLOCK) == 0,
              fcntl(writer, F_SETNOSIGPIPE, 1) == 0 else { throw Problem.command }
        try Task.checkCancellation()
        do { try process.run() } catch { throw Problem.missing }
        defer {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
        }

        // Drain replies while streaming. A stalled USB connection must not block cancellation.
        var reply = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        var pending = Data()
        var sent: Int64 = 0
        var writing = input != nil
        var interrupted = false
        var lastReport = 0.0
        var eof = false
        var lastActivity = ProcessInfo.processInfo.systemUptime
        while !eof || process.isRunning {
            try Task.checkCancellation()
            guard ProcessInfo.processInfo.systemUptime - lastActivity < 30 else { throw Problem.timeout }
            var descriptors = [
                pollfd(fd: eof ? -1 : reader, events: Int16(POLLIN), revents: 0),
                pollfd(fd: writing ? writer : -1, events: Int16(POLLOUT), revents: 0)
            ]
            if poll(&descriptors, 2, 100) < 0 {
                if errno == EINTR { continue }
                throw Problem.command
            }
            if descriptors[0].revents != 0 {
                let count = read(reader, &buffer, buffer.count)
                if count < 0 && errno != EINTR && errno != EAGAIN { throw Problem.command }
                if count == 0 { eof = true }
                if count > 0 {
                    reply.append(contentsOf: buffer.prefix(count))
                    guard reply.count < 16 * 1024 * 1024 else { throw Problem.command }
                    lastActivity = ProcessInfo.processInfo.systemUptime
                }
            }
            if descriptors[1].revents != 0, let input {
                if pending.isEmpty {
                    do { pending = try input.read(upToCount: 256 * 1024) ?? Data() }
                    catch { throw Problem.source }
                }
                if pending.isEmpty {
                    try stdin.fileHandleForWriting.close()
                    writing = false
                } else {
                    let count = pending.withUnsafeBytes { write(writer, $0.baseAddress, $0.count) }
                    if count < 0 && errno == EAGAIN { continue }
                    if count < 0 && errno == EPIPE {
                        interrupted = true
                        writing = false
                        continue
                    }
                    guard count > 0 else { throw Problem.disconnected }
                    pending.removeFirst(count)
                    sent += Int64(count)
                    lastActivity = ProcessInfo.processInfo.systemUptime
                    if lastActivity - lastReport >= 0.1 {
                        progress(sent)
                        lastReport = lastActivity
                    }
                }
            }
        }
        guard let result = String(data: reply, encoding: .utf8) else { throw Problem.command }
        switch process.terminationStatus {
        case 0:
            guard !writing, !interrupted else { throw Problem.disconnected }
            if input != nil { progress(sent) }
            return result
        case 40: throw Problem.disconnected
        case 41: throw Problem.storage
        case 42: throw Problem.conflict
        case 43: throw Problem.verification
        case 44: throw Problem.finalisation
        case 45: throw Problem.space
        default: throw Problem.command
        }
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
        return label.isEmpty ? id : label
    }
    public var profile: String {
        if name.localizedCaseInsensitiveContains("retroid") { return "Retroid" }
        if name.localizedCaseInsensitiveContains("AYN") { return "AYN" }
        return "Android"
    }
}

public struct Discovery: Sendable {
    let transport: any Transport
    public init(_ transport: any Transport) { self.transport = transport }

    public func devices() throws -> [Device] {
        let list = try transport.run(["devices", "-l"], input: nil) { _ in }
        guard list.contains("List of devices attached") else { throw Problem.command }
        var devices: [Device] = []
        for line in list.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 2, fields.contains(where: { $0.hasPrefix("usb:") }),
                  let token = fields.first(where: { $0.hasPrefix("transport_id:") }) else { continue }
            let number = String(token.dropFirst("transport_id:".count))
            guard let value = UInt64(number), value > 0 else { continue }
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
                    let answer = try transport.run(["-t", number, "shell", "-T", "-n", command], input: nil) { _ in }
                    let values = answer.components(separatedBy: "\n")
                    guard values.count == 5, !values[0].isEmpty, values[0] == device.id else {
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
            devices.append(device)
        }
        return devices
    }
}

func quote(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
}
