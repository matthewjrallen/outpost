import Foundation
import Testing
@testable import OutpostCore

private struct Fixture {
    let root: URL
    let source: Source
    let game = Path(parts: ["gba", "Été '$(touch bad)' 🕹.gba"])
    let data = Data(repeating: 0xa5, count: 700_001)
    let device: Device
    let destination = Destination(path: Path(parts: ["emulated", "0", "ROMs"]), identity: "1:2")

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("gba"), withIntermediateDirectories: true)
        try data.write(to: root.appendingPathComponent(game.text))
        source = try Source(root)
        device = Device(id: "Nova", transport: "7", status: .connected, manufacturer: "Retroid", hardware: "Nova")
    }

    func remove() { try? FileManager.default.removeItem(at: root) }

    func plan(_ storage: any Storage) throws -> Plan {
        try Plan(source: source, selection: [.root, game], storage: storage, destination: destination)
    }
}

private struct Mock: Storage {
    let device: Device
    var free: Int64 = 1_000_000
    var exists = false
    var failure: Problem?
    func available(_ destination: Destination) throws -> Int64 { free }
    func conflict(_ destination: Destination, _ path: Path) throws -> Bool { exists }
    func copy(_ destination: Destination, _ file: File, from source: Source, progress: OutpostCore.Progress) throws {
        if let failure { throw failure }
        Issue.record("Unexpected write")
    }
}

private struct Responses: Transport {
    func run(_ arguments: [String], input: FileHandle?, progress: OutpostCore.Progress) throws -> String {
        if arguments == ["devices", "-l"] {
            return """
                List of devices attached
                A device usb:1-1 transport_id:3
                B device usb:1-2 transport_id:4
                C unauthorized usb:1-3 transport_id:5
                D offline usb:1-4 transport_id:6
                network:5555 device transport_id:7
                """
        }
        switch arguments[1] {
        case "3": return "A\nRetroid\nNova\n14\n"
        case "4": return "B\nAYN\nThor\n15\n"
        default: throw Problem.command
        }
    }
}

@Test func discovery() throws {
    let devices = try Discovery(Responses()).devices()
    #expect(devices.map(\.status) == [.connected, .connected, .unauthorised, .offline])
    #expect(devices.map(\.profile) == ["Retroid", "AYN", "Android", "Android"])
    #expect(devices[1].android == "15")
    #expect(devices[0].identity != devices[1].identity)
    #expect(ADB.locate("/missing/adb") == nil)
    #expect(ADB.locate("/tmp") == nil)
}

@Test func pathsAndMetadata() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    for name in ["..", ".", "", "a/b", "file\nname", "a\\b", "a\0b"] {
        #expect(throws: Problem.unsafe) { try Path(parts: [name]).check() }
    }
    for name in [".DS_Store", "._game", ".Spotlight-V100", ".Trashes", ".fseventsd", "saves", "game.sav", "game.state1"] {
        try fixture.data.write(to: fixture.root.appendingPathComponent(name))
    }
    let link = fixture.root.appendingPathComponent("linked")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: fixture.root)
    #expect(throws: Problem.unsafe) { try fixture.source.files([Path(parts: ["linked", "gba"])]) }
    #expect(try fixture.source.files([.root]).map(\.path) == [fixture.game])
    #expect(quote("a'b") == "'a'\\''b'")
}

@Test func sourceUnavailable() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let moved = fixture.root.appendingPathExtension("offline")
    try FileManager.default.moveItem(at: fixture.root, to: moved)
    defer { try? FileManager.default.removeItem(at: moved) }
    #expect(throws: Problem.source) { try fixture.source.entries(.root) }
    try FileManager.default.createDirectory(at: fixture.root, withIntermediateDirectories: false)
    #expect(throws: Problem.source) { try fixture.source.check() }
    fixture.remove()
    try FileManager.default.moveItem(at: moved, to: fixture.root)
    try fixture.source.check()
}

@Test func planAndRevalidation() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let storage = Mock(device: fixture.device)
    let plan = try fixture.plan(storage)
    #expect(plan.files.count == 1)
    #expect(plan.total == fixture.data.count)
    #expect(plan.ready)
    let full = Mock(device: fixture.device, free: 10)
    #expect(try !fixture.plan(full).ready)
    #expect(throws: Problem.space) { try plan.execute(storage: full) { _ in } }
    let conflict = Mock(device: fixture.device, exists: true)
    #expect(try fixture.plan(conflict).conflicts == [fixture.game])
    try plan.execute(storage: conflict) { _ in }
    let other = Mock(device: Device(id: "Thor", transport: "8", status: .connected))
    #expect(throws: Problem.disconnected) { try plan.execute(storage: other) { _ in } }
    for error in [Problem.verification, .disconnected, .storage] {
        let failed = Mock(device: fixture.device, failure: error)
        #expect(throws: error) { try plan.execute(storage: failed) { _ in } }
    }
    try Data().write(to: fixture.root.appendingPathComponent(fixture.game.text))
    #expect(throws: Problem.source) { try plan.execute(storage: storage) { _ in } }
}

@Test func cancellation() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let storage = Mock(device: fixture.device)
    let plan = try fixture.plan(storage)
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        try plan.execute(storage: storage) { _ in }
    }
    await #expect(throws: CancellationError.self) { try await task.value }
}

@Test func isolatedShellTransfer() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let canonical = try #require(realpath(fixture.root.path, nil))
    defer { free(canonical) }
    let remote = URL(fileURLWithPath: String(cString: canonical)).appendingPathComponent("remote")
    let folder = remote.appendingPathComponent(fixture.destination.path.text)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let executable = fixture.root.appendingPathComponent("mock-adb")
    // Run the generated shell command in a private directory with macOS equivalents of Toybox.
    let script = """
        #!/bin/sh
        [ "$1" = -t ] && [ "$2" = 7 ] && [ "$3" = shell ] && [ "$4" = -T ] || exit 1
        shift 4
        if [ "$1" = -n ]; then shift; fi
        getprop() {
            case "$1" in
            ro.serialno) echo Nova ;;
            ro.product.manufacturer) echo Retroid ;;
            esac
        }
        stat() {
            if [ "$2" = %s ]; then /usr/bin/stat -f %z "$3"
            else /usr/bin/stat -f %d:%i "$3"; fi
        }
        ln() { [ "$1" = -T ] && /bin/ln "$2" "$3"; }
        eval "$1"
        """
    try script.write(to: executable, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    let storage = Android(device: fixture.device, transport: LocalShell(adb: ADB(executable.path), root: remote))
    let destination = try storage.folder(fixture.destination.path)
    let plan = try Plan(source: fixture.source, selection: [fixture.game], storage: storage, destination: destination)
    let target = folder.appendingPathComponent(fixture.game.text)
    for (command, expected) in [("ln() { return 1; }", Problem.finalisation),
                                ("cat() { head -c 1; /bin/cat > /dev/null; }", Problem.verification)] {
        let failure = script.replacingOccurrences(of: "eval ", with: command + "\neval ")
        try failure.write(to: executable, atomically: false, encoding: .utf8)
        #expect(throws: expected) { try plan.execute(storage: storage) { _ in } }
        #expect(!FileManager.default.fileExists(atPath: target.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.deletingLastPathComponent().path).isEmpty)
    }
    try script.write(to: executable, atomically: false, encoding: .utf8)
    try plan.execute(storage: storage) { _ in }
    #expect(try Data(contentsOf: target) == fixture.data)
    #expect(try Data(contentsOf: fixture.root.appendingPathComponent(fixture.game.text)) == fixture.data)
    #expect(try FileManager.default.contentsOfDirectory(atPath: target.deletingLastPathComponent().path) == [fixture.game.name])
    let original = Data("existing".utf8)
    try original.write(to: target)
    try plan.execute(storage: storage) { _ in }
    #expect(try Data(contentsOf: target) == original)
    #expect(throws: Problem.unsafe) { try storage.folder(Path(parts: ["emulated", "0", ".."])) }
}

private struct LocalShell: Transport {
    let adb: ADB
    let root: URL
    func run(_ arguments: [String], input: FileHandle?, progress: OutpostCore.Progress) throws -> String {
        var args = arguments
        let index = args.count - 1
        args[index] = args[index].replacingOccurrences(of: "/storage", with: root.path)
        return try adb.run(args, input: input, progress: progress)
    }
}
