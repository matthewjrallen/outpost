import Foundation

public struct Destination: Codable, Sendable, Hashable {
    public let path: Path
    public let identity: String
    public var label: String { "/storage/" + path.text }
}

public struct Android: Sendable {
    public let device: Device
    let transport: any Transport
    public init(device: Device, transport: any Transport) {
        self.device = device
        self.transport = transport
    }

    func shell(_ script: String) throws -> String {
        guard device.status == .connected else { throw Problem.disconnected }
        let properties = [("ro.serialno", device.hardware), ("ro.product.manufacturer", device.manufacturer),
                          ("ro.product.model", device.model)]
        let checks = properties.filter { !$0.1.isEmpty }.map { key, value in
            "[ \"$(getprop \(key))\" = \(quote(value)) ] || exit 40"
        }.joined(separator: "\n")
        return try transport.run(["-t", device.transport, "shell", "-T", "-n", checks + "\n" + script])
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

    func enter(_ destination: Destination) throws -> String {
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

    public func available(_ destination: Destination) throws -> Int64 {
        let result = try shell(enter(destination) + "df -k .")
        guard let line = result.split(whereSeparator: \.isNewline).last,
              let field = line.split(whereSeparator: \.isWhitespace).dropFirst(3).first,
              let kb = Int64(field), kb >= 0, kb <= Int64.max / 1024 else { throw Problem.storage }
        return kb * 1024
    }
}
