import Foundation

public struct Destination: Codable, Sendable, Hashable {
    public let path: Path
    public let identity: String
    public var label: String { "/storage/" + path.text }
}

public protocol Storage: Sendable {
    var device: Device { get }
    func available(_ destination: Destination) throws -> Int64
    func conflict(_ destination: Destination, _ path: Path) throws -> Bool
    func copy(_ destination: Destination, _ file: File, from source: Source, progress: Progress) throws
}

public struct Android: Storage {
    public let device: Device
    private let transport: any Transport
    public init(device: Device, transport: any Transport) {
        self.device = device
        self.transport = transport
    }

    private func shell(_ script: String, input: FileHandle? = nil, progress: Progress = { _ in }) throws -> String {
        guard device.status == .connected, !device.hardware.isEmpty else { throw Problem.disconnected }
        let properties = [("ro.serialno", device.hardware), ("ro.product.manufacturer", device.manufacturer),
                          ("ro.product.model", device.model)]
        let checks = properties.map { key, value in
            "[ \"$(getprop \(key))\" = \(quote(value)) ] || exit 40"
        }.joined(separator: "\n")
        var args = ["-t", device.transport, "shell", "-T"]
        if input == nil { args.append("-n") }
        args.append(checks + "\n" + script)
        return try transport.run(args, input: input, progress: progress)
    }

    public func volumes() throws -> [String] {
        let result = try shell("""
            for volume in /storage/*; do
                [ -d "$volume" ] && [ ! -L "$volume" ] && printf '%s\\n' "${volume##*/}"
            done
            exit 0
            """)
        return result.split(separator: "\n").map(String.init).filter {
            $0 == "emulated" || $0.range(of: "^[a-fA-F0-9]{4}-[a-fA-F0-9]{4}$", options: .regularExpression) != nil
        }.map { $0 == "emulated" ? "emulated/0" : $0 }.sorted()
    }

    private func enter(_ path: Path) throws -> String {
        try path.check()
        guard let root = path.parts.first,
              root == "emulated" && path.parts.dropFirst().first == "0"
                || root.range(of: "^[a-fA-F0-9]{4}-[a-fA-F0-9]{4}$", options: .regularExpression) != nil
        else { throw Problem.unsafe }
        var script = "cd /storage || exit 41\n"
        for part in path.parts {
            let name = quote("./" + part)
            script += "[ ! -L \(name) ] && cd \(name) || exit 41\n"
        }
        script += "[ \"$(pwd -P)\" = \(quote("/storage/" + path.text)) ] || exit 41\n"
        return script
    }

    private func enter(_ destination: Destination) throws -> String {
        try enter(destination.path) + """
        [ "$(stat -c '%d:%i' .)" = \(quote(destination.identity)) ] || exit 41

        """
    }

    public func folder(_ path: Path) throws -> Destination {
        let id = try shell(enter(path) + "stat -c '%d:%i' .").trimmingCharacters(in: .newlines)
        guard id.range(of: "^[0-9]+:[0-9]+$", options: .regularExpression) != nil else { throw Problem.storage }
        return Destination(path: path, identity: id)
    }

    public func directories(_ destination: Destination) throws -> [String] {
        let output = try shell(enter(destination) + """
            [ -r . ] && [ -x . ] || exit 41
            for item in ./*; do
                [ -d "$item" ] && [ ! -L "$item" ] && printf '%s\\0' "${item#./}"
            done
            exit 0
            """)
        return output.split(separator: "\0").map(String.init).filter(Path.valid).sorted()
    }

    public func create(_ destination: Destination, name: String) throws {
        guard Path.valid(name), !name.hasPrefix(".") else { throw Problem.unsafe }
        try destination.path.child(name).check()
        _ = try shell(enter(destination) + "mkdir \(quote("./" + name)) || exit 41")
    }

    private let free = """
        free=$(df -k . | awk 'END {print $4}')
        case "$free" in ''|*[!0-9]*) exit 41;; esac

        """

    public func available(_ destination: Destination) throws -> Int64 {
        let result = try shell(enter(destination) + free + "echo \"$free\"")
        guard let kb = Int64(result.trimmingCharacters(in: .newlines)), kb >= 0, kb <= Int64.max / 1024
        else { throw Problem.storage }
        return kb * 1024
    }

    private func parent(_ destination: Destination, _ path: Path, create: Bool) throws -> String {
        try path.check()
        guard !path.parts.isEmpty, !path.parts.contains(where: Path.excluded) else { throw Problem.unsafe }
        try Path(parts: destination.path.parts + path.parts).check()
        var script = try enter(destination)
        var parent = destination.path
        for part in path.parts.dropLast() {
            parent = parent.child(part)
            let name = quote("./" + part)
            script += "[ ! -L \(name) ] || exit 41\n"
            script += "if [ ! -e \(name) ]; then "
            script += create ? "mkdir \(name) || exit 41; " : "echo absent; exit 0; "
            script += "fi\n[ -d \(name) ] || exit 42\ncd \(name) || exit 41\n"
            script += "[ \"$(pwd -P)\" = \(quote("/storage/" + parent.text)) ] || exit 41\n"
        }
        script += "target=\(quote("./" + path.name))\n"
        script += "[ ! -e \"$target\" ] && [ ! -L \"$target\" ] || exit 42\n"
        return script
    }

    public func conflict(_ destination: Destination, _ path: Path) throws -> Bool {
        do {
            let result = try shell(parent(destination, path, create: false) + "echo absent")
            guard result == "absent\n" else { throw Problem.storage }
            return false
        } catch Problem.conflict { return true }
    }

    public func copy(_ destination: Destination, _ file: File, from source: Source, progress: Progress) throws {
        let input = try source.open(file)
        let stage = "./.outpost-" + UUID().uuidString
        let script = try parent(destination, file.path, create: true) + free + """
            [ "$free" -ge \(file.size / 1024 + (file.size % 1024 == 0 ? 0 : 1)) ] || exit 45
            stage=\(quote(stage))
            mkdir "$stage" || exit 41
            trap 'rm -f "$stage/part" "$stage/test"; rmdir "$stage"' EXIT
            set -C
            : > "$stage/test" || exit 41
            ln -T "$stage/test" "$stage/part" || exit 44
            rm "$stage/part" "$stage/test" || exit 41
            cat > "$stage/part" || exit 43
            [ -f "$stage/part" ] && [ ! -L "$stage/part" ] || exit 43
            [ "$(stat -c %s "$stage/part")" = \(file.size) ] || exit 43
            [ ! -L "$target" ] && [ ! -e "$target" ] || exit 42
            if ! ln -T "$stage/part" "$target"; then
                [ ! -e "$target" ] && [ ! -L "$target" ] || exit 42
                exit 44
            fi
            [ "$(stat -c %s "$target")" = \(file.size) ] || exit 43
            echo verified
            """
        let reply = try shell(script, input: input, progress: progress)
        guard reply == "verified\n" else { throw Problem.verification }
        try file.check(input)
        try source.check()
    }
}
