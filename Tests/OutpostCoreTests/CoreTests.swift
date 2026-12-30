import Foundation
import Testing
@testable import OutpostCore

private struct Fixture {
    let root: URL
    let folder: URL
    let source: Source
    let executable: URL
    let data = Data(repeating: 0xa5, count: 700_001)
    let directory = "/storage/emulated/0/ROMs 日本"
    var target: URL { folder.appendingPathComponent(source.url.lastPathComponent) }
    var adb: ADB { ADB(executable.path) }

    init(_ mode: String = "normal") throws {
        let canonical = try #require(realpath(FileManager.default.temporaryDirectory.path, nil))
        defer { free(canonical) }
        root = URL(fileURLWithPath: String(cString: canonical)).appendingPathComponent(UUID().uuidString)
        folder = root.appendingPathComponent(directory)
        executable = root.appendingPathComponent("platform-tools/adb")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        let game = root.appendingPathComponent("Été '$(touch bad)' 🕹.gba")
        try data.write(to: game)
        source = try Source(game)

        // Substitute a disposable storage tree and macOS equivalents for Android commands.
        let script = """
        #!/bin/bash
        mode=\(mode)
        root=\(quote(root.path))
        if [[ $1 == devices && $2 == -l ]]; then
            echo 'List of devices attached'
            echo 'First device usb:1-1 transport_id:3'
            echo 'Second device usb:1-2 transport_id:7'
            echo 'C unauthorized usb:1-3 transport_id:5'
            echo 'D offline usb:1-4 transport_id:6'
            echo 'network:5555 device transport_id:8'
            exit 0
        fi
        [[ $1 == -t ]] || exit 40
        if [[ $2 == 3 && $3 == shell && $6 == getprop* ]]; then
            printf '\\nRetroid\\nNova\\n14\\n'
            exit 0
        fi
        [[ $2 == 7 ]] || exit 40
        if [[ $3 == push ]]; then
            touch "$root/push-attempted"
            [[ $# == 5 && $5 == /storage/*/.outpost-*/part ]] || exit 41
            case $mode in
                short) head -c 1 "$4" > "$root$5"; exit 0 ;;
                stalled) touch "$root$5" "$root/started"; exec sleep 10 ;;
                failed) echo "device offline" >&2; exit 1 ;;
            esac
            cp "$4" "$root$5" || exit 1
            if [[ $mode == changed ]]; then printf competitor > "$root/storage/emulated/0/ROMs 日本/${4##*/}"; fi
            echo "$4: 1 file pushed, 0 skipped." >&2
            exit 0
        fi
        [[ $3 == shell && $4 == -T && $5 == -n ]] || exit 1
        getprop() {
            case "$1" in
            ro.serialno) echo hardware ;;
            ro.product.manufacturer) echo AYN ;;
            ro.product.model) echo Thor ;;
            *) echo 15 ;;
            esac
        }
        stat() {
            if [[ $2 == %s ]]; then
                if [[ $mode == wrongFinal && $3 == ./* ]]; then echo 0
                else /usr/bin/stat -f %z "$3"; fi
            elif [[ $2 == %d:%i:%s:%Y:%Z ]]; then /usr/bin/stat -f %d:%i:%z:%m:%c "$3"
            else /usr/bin/stat -f %d:%i "$3"; fi
        }
        df() { if [[ $mode == full ]]; then echo "disk 1 1 0"; else /bin/df "$@"; fi; }
        mv() {
            [[ $mode != lateFailure ]] || return 1
            if [[ $mode == race ]]; then printf competitor > "$3"; fi
            case "$1" in
                -nT) /bin/mv -n "$2" "$3" ;;
                -fT) /bin/mv -f "$2" "$3" ;;
                *) return 1 ;;
            esac
        }
        eval "${6//\\/storage/$root/storage}"
        """
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
    func android() throws -> Android {
        Android(device: try Discovery(adb).devices()[1], transport: adb)
    }
}

@Test func discovery() throws {
    let f = try Fixture()
    defer { f.remove() }
    #expect(ADB.locate(f.executable.path) == f.executable.path)
    #expect(ADB.locate(environment: ["ANDROID_HOME": f.root.path]) == f.executable.path)
    #expect(ADB.locate(environment: ["ANDROID_SDK_ROOT": f.root.path]) == f.executable.path)
    #expect(ADB.locate("/missing/adb") == nil)
    #expect(ADB.locate("/tmp") == nil)
    let devices = try Discovery(f.adb).devices()
    #expect(devices.map(\.status) == [.connected, .connected, .unauthorised, .offline])
    #expect(devices[0].name == "Retroid Nova")
    #expect(devices[1].name == "AYN Thor")
    #expect(devices[0].identity != devices[1].identity)
    #expect(ADB.summary("/Users/private/game: 1 file pushed, 0 skipped.") == "1 file pushed, 0 skipped.")
    #expect(ADB.summary("ln: cannot create hard link from secret: Function not implemented") == "Function not implemented")
    #expect(ADB.summary("device 'sensitive' not found") == "not found")
}

@Test func pathsAndMetadata() throws {
    let f = try Fixture()
    defer { f.remove() }
    for name in ["..", ".", "", "a/b", "file\nname", "a\\b", "a\0b"] {
        #expect(throws: Problem.unsafe) { try Path(parts: [name]).check() }
    }
    for name in [".DS_Store", "._game", "game.sav", "game.state1"] {
        #expect(throws: Problem.unsafe) { try Source(f.root.appendingPathComponent(name)) }
    }
    let android = try f.android()
    let link = f.folder.appendingPathComponent("link")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: f.source.url)
    #expect(throws: Problem.source) { try Source(link) }
    #expect(throws: Problem.storage) { try android.folder(Path(directory: f.directory + "/link")) }
    #expect(throws: Problem.unsafe) { try android.folder(Path(directory: "/storage/emulated/0/..")) }
    #expect(throws: Problem.unsafe) { try android.folder(Path(directory: "/storage/other")) }
    #expect(try android.directories(android.folder(Path(directory: "/storage/emulated/0"))) == ["ROMs 日本"])
}

@Test func verifiedCopyAndConflict() async throws {
    let f = try Fixture()
    defer { f.remove() }
    let android = try f.android()
    let result = try await android.copy(f.source, to: f.directory) { _ in }
    #expect(result.label == f.directory)
    #expect(try Data(contentsOf: f.target) == f.data)
    #expect(try FileManager.default.contentsOfDirectory(atPath: f.folder.path) == [f.source.url.lastPathComponent])
    let original = Data("existing".utf8)
    try original.write(to: f.target)
    await #expect(throws: Problem.conflict) { try await android.copy(f.source, to: f.directory) { _ in } }
    #expect(try Data(contentsOf: f.target) == original)
    #expect(try Data(contentsOf: f.source.url) == f.data)
}

@Test(arguments: ["short", "wrongFinal", "race", "lateFailure", "failed", "full"])
func failure(_ mode: String) async throws {
    let f = try Fixture(mode)
    defer { f.remove() }
    let expected: Problem = switch mode {
    case "race": .conflict
    case "lateFailure": .finalisation
    case "failed": .disconnected
    case "full": .space
    default: .verification
    }
    let android = try f.android()
    await #expect(throws: expected) { try await android.copy(f.source, to: f.directory) { _ in } }
    #expect(try Data(contentsOf: f.source.url) == f.data)
    let pushed = FileManager.default.fileExists(atPath: f.root.appendingPathComponent("push-attempted").path)
    #expect(pushed == (mode != "full"))
    if mode == "race" { #expect(try Data(contentsOf: f.target) == Data("competitor".utf8)) }
    if mode != "race" && mode != "wrongFinal" {
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.folder.path).isEmpty)
    }
}

@Test func changedInputs() async throws {
    let f = try Fixture()
    defer { f.remove() }
    let stale = Android(device: Device(id: "Other", transport: "7", status: .connected), transport: f.adb)
    await #expect(throws: Problem.disconnected) { try await stale.copy(f.source, to: f.directory) { _ in } }
    try Data([1]).write(to: f.source.url)
    await #expect(throws: Problem.source) { try await stale.copy(f.source, to: f.directory) { _ in } }
    #expect(try FileManager.default.contentsOfDirectory(atPath: f.folder.path).isEmpty)
}

@Test @MainActor func cancellation() async throws {
    let f = try Fixture("stalled")
    defer { f.remove() }
    let android = try f.android()
    let job = Task.detached { try await android.copy(f.source, to: f.directory) { _ in } }
    let marker = f.root.appendingPathComponent("started")
    for _ in 0..<250 where !FileManager.default.fileExists(atPath: marker.path) {
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(FileManager.default.fileExists(atPath: marker.path))
    job.cancel()
    await #expect(throws: CancellationError.self) { try await job.value }
    #expect(try FileManager.default.contentsOfDirectory(atPath: f.folder.path).isEmpty)
    #expect(try Data(contentsOf: f.source.url) == f.data)
}

@Test func missingUSBPath() throws {
    struct USB: Transport {
        func run(_ arguments: [String]) throws -> String {
            switch arguments {
            case ["devices", "-l"]: return "List of devices attached\nOnly device transport_id:9\n"
            case ["-d", "get-serialno"]: return "Only\n"
            default:
                guard arguments.first == "-t", arguments[1] == "9", arguments[2] == "shell" else {
                    throw Problem.command
                }
                return "\n\n\n14\n"
            }
        }
    }
    let devices = try Discovery(USB()).devices()
    #expect(devices.map(\.status) == [.connected])
    #expect(devices.first?.name == "Android handheld")
}

@Test func simultaneousCopies() async throws {
    let f = try Fixture()
    defer { f.remove() }
    let android = try f.android()
    let results = await withTaskGroup(of: String.self) { group in
        for _ in 0..<2 {
            group.addTask {
                do {
                    _ = try await android.copy(f.source, to: f.directory) { _ in }
                    return "verified"
                } catch Problem.conflict { return "conflict" }
                catch { return error.localizedDescription }
            }
        }
        var values = [String]()
        for await value in group { values.append(value) }
        return values.sorted()
    }
    #expect(results == ["conflict", "verified"])
    #expect(try Data(contentsOf: f.target) == f.data)
    #expect(try FileManager.default.contentsOfDirectory(atPath: f.folder.path).count == 1)
}

@Test func explicitReplacement() async throws {
    let f = try Fixture()
    defer { f.remove() }
    let android = try f.android()
    let original = Data("previous".utf8)
    try original.write(to: f.target)
    await #expect(throws: CancellationError.self) {
        try await android.copy(f.source, to: f.directory, review: { existing in
            #expect(existing == Int64(original.count))
            return .cancel
        }) { _ in }
    }
    #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("push-attempted").path))
    #expect(try Data(contentsOf: f.target) == original)
    _ = try await android.copy(f.source, to: f.directory, review: { existing in
        #expect(existing == Int64(original.count))
        return .replace
    }) { _ in }
    #expect(try Data(contentsOf: f.target) == f.data)
    #expect(try Data(contentsOf: f.source.url) == f.data)
    await #expect(throws: Problem.conflict) { try await android.copy(f.source, to: f.directory) { _ in } }
}

@Test(arguments: ["changed", "short", "failed", "lateFailure"])
func replacementFailure(_ mode: String) async throws {
    let f = try Fixture(mode)
    defer { f.remove() }
    let android = try f.android()
    let original = Data("previous".utf8)
    try original.write(to: f.target)
    let expected: Problem = switch mode {
    case "changed": .conflict
    case "short": .verification
    case "failed": .disconnected
    default: .finalisation
    }
    await #expect(throws: expected) {
        try await android.copy(f.source, to: f.directory, review: { existing in
            #expect(existing != nil)
            return .replace
        }) { _ in }
    }
    #expect(try Data(contentsOf: f.target) == (mode == "changed" ? Data("competitor".utf8) : original))
    #expect(try FileManager.default.contentsOfDirectory(atPath: f.folder.path).count == 1)
}

@Test(arguments: ["link", "folder"])
func refuseUnsafeReplacement(_ type: String) async throws {
    let f = try Fixture()
    defer { f.remove() }
    if type == "link" {
        try FileManager.default.createSymbolicLink(at: f.target, withDestinationURL: f.source.url)
    } else {
        try FileManager.default.createDirectory(at: f.target, withIntermediateDirectories: false)
    }
    let android = try f.android()
    await #expect(throws: Problem.conflict) {
        try await android.copy(f.source, to: f.directory, review: { _ in
            Issue.record("Unexpected replacement prompt")
            return .replace
        }) { _ in }
    }
    #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("push-attempted").path))
}


@Test func fileAppearsDuringReview() async throws {
    let f = try Fixture()
    defer { f.remove() }
    let android = try f.android()
    let other = Data("another writer".utf8)
    await #expect(throws: Problem.conflict) {
        try await android.copy(f.source, to: f.directory, review: { existing in
            #expect(existing == nil)
            do { try other.write(to: f.target) } catch { Issue.record(error) }
            return .copy
        }) { _ in }
    }
    #expect(try Data(contentsOf: f.target) == other)
    #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("push-attempted").path))
}
