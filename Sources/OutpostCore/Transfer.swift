import Foundation

extension Android {
    public enum Decision: Sendable { case copy, replace, cancel }

    public func copy(
        _ source: Source, to directory: String,
        review: @Sendable (_ existingBytes: Int64?) async -> Decision = { _ in .copy },
        report: @Sendable (String) -> Void
    ) async throws -> Destination {
        try Task.checkCancellation()
        try source.check()
        report("Checking USB authorisation…")
        guard device.status == .connected, try Discovery(transport).devices().contains(device) else {
            throw Problem.disconnected
        }
        let destination = try folder(Path(directory: directory))
        let enter = try enter(destination)
        let target = quote("./" + source.url.lastPathComponent)
        let regular = "[ ! -L \(target) ] && [ -f \(target) ] || exit 42\n"
        let fingerprint = "stat -c '%d:%i:%s:%Y:%Z' \(target)"
        let snapshot = try shell(enter + """
            [ -w . ] && [ -x . ] || exit 41
            [ ! -L \(target) ] || exit 42
            if [ -e \(target) ]; then
                \(regular)
                \(fingerprint) || exit 41
            else
                echo absent
            fi
            """).trimmingCharacters(in: .newlines)
        let unchanged: String
        let existing: Int64?
        if snapshot == "absent" {
            existing = nil
            unchanged = "[ ! -e \(target) ] && [ ! -L \(target) ] || exit 42\n"
        } else {
            let fields = snapshot.components(separatedBy: ":")
            guard fields.count == 5, fields.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }),
                  let bytes = Int64(fields[2]) else { throw Problem.storage }
            existing = bytes
            unchanged = regular + "[ \"$(\(fingerprint))\" = \(quote(snapshot)) ] || exit 42\n"
        }
        report("Destination accessible · checking space…")
        guard try available(destination) >= source.size else { throw Problem.space }
        try Task.checkCancellation()
        let decision = await review(existing)
        guard decision != .cancel else { throw CancellationError() }
        guard decision == (existing == nil ? .copy : .replace) else { throw Problem.conflict }
        try Task.checkCancellation()
        try source.check()
        if existing != nil { report("Replacement confirmed for this file.") }

        let stage = ".outpost-" + UUID().uuidString
        let part = stage + "/part"
        let id = try shell(enter + unchanged + """
            umask 077
            mkdir \(stage) || exit 41
            stat -c '%d:%i' \(stage)
            """).trimmingCharacters(in: .newlines)
        guard id.range(of: "^[0-9]+:[0-9]+$", options: .regularExpression) != nil else { throw Problem.storage }
        let pinned = enter + """
            [ ! -L \(stage) ] && [ "$(stat -c '%d:%i' \(stage))" = '\(id)' ] || exit 41

            """
        let cleanup = pinned + """
            if [ -f \(part) ] && [ ! -L \(part) ]; then rm \(part) || exit 41; fi
            rmdir \(stage) || exit 41
            """
        var started = false
        do {
            guard try shell(pinned + unchanged + """
                [ ! -e \(part) ] && [ ! -L \(part) ] || exit 42
                echo ready
                """) == "ready\n" else { throw Problem.storage }
            try source.check()
            try Task.checkCancellation()
            report("Copying ROM…")
            report("adb -t <selected USB transport> push <source> <temporary file>")
            started = true
            _ = try transport.run(["-t", device.transport, "push", source.url.path, destination.label + "/" + part])
            try Task.checkCancellation()
            try source.check()
            let check = """
                [ -f \(part) ] && [ ! -L \(part) ] || exit 43
                [ "$(stat -c %s \(part))" = \(source.size) ] || exit 43

                """
            guard try shell(pinned + check + "echo staged") == "staged\n" else { throw Problem.verification }
            report("Temporary file verified · \(source.size) bytes")
            try Task.checkCancellation()
            // Toybox can skip a conflicting mv -n with exit 0. Check both names.
            // External writers can still race the last check on shared storage.
            let flags = decision == .replace ? "-fT" : "-nT"
            report("Finalising ROM…")
            let publish = pinned + check + unchanged + """
                mv \(flags) \(part) \(target) || exit 44
                if [ -e \(part) ] || [ -L \(part) ]; then
                    [ ! -e \(target) ] && [ ! -L \(target) ] || exit 42
                    exit 44
                fi
                [ ! -L \(target) ] && [ -f \(target) ] || exit 43
                stat -c %s \(target) || exit 43
                """
            guard try shell(publish) == "\(source.size)\n" else { throw Problem.verification }
            report("Final file verified · \(source.size) bytes")
        } catch {
            if !(await clean(started ? cleanup : pinned + "rmdir \(stage)")) { report("Temporary folder may remain on the handheld.") }
            throw error
        }
        if !(await clean(pinned + "rmdir \(stage)")) { report("Temporary folder may remain on the handheld.") }
        return destination
    }

    // Cancellation stops push, but shouldn't cancel the bounded cleanup command.
    private func clean(_ script: String) async -> Bool {
        await Task.detached { (try? shell(script)) != nil }.value
    }
}
