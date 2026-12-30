import Foundation

extension Android {
    public func copy(_ source: Source, to directory: String, report: @Sendable (String) -> Void) async throws -> Destination {
        try Task.checkCancellation()
        try source.check()
        report("Checking USB authorisation…")
        guard device.status == .connected, try Discovery(transport).devices().contains(device) else {
            throw Problem.disconnected
        }
        let destination = try folder(Path(directory: directory))
        let enter = try enter(destination)
        let target = quote("./" + source.url.lastPathComponent)
        let absent = """
            [ ! -e \(target) ] && [ ! -L \(target) ] || exit 42

            """
        guard try shell(enter + absent + "[ -w . ] && [ -x . ] || exit 41; echo accessible") == "accessible\n"
        else { throw Problem.storage }
        report("Destination accessible · checking space…")
        guard try available(destination) >= source.size else { throw Problem.space }

        let stage = ".outpost-" + UUID().uuidString
        let part = stage + "/part"
        let id = try shell(enter + absent + """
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
            // Probe inside our private staging directory before sending a large file.
            // The real link must still be exclusive if a writer arrives after this check.
            report("Checking safe finalisation…")
            let capability = try shell(pinned + """
                [ ! -e \(part) ] && [ ! -L \(part) ] || exit 42
                set -C
                : > \(stage)/probe || exit 41
                trap 'rm \(stage)/probe' EXIT
                if ln -T \(stage)/probe \(stage)/link; then
                    rm \(stage)/link || exit 41
                    echo supported
                else
                    echo unsupported
                fi
                """)
            if capability == "unsupported\n" {
                report("Storage rejected the atomic hard-link check (ln -T).")
                throw Problem.unsupported
            }
            guard capability == "supported\n" else { throw Problem.storage }
            try source.check()
            try Task.checkCancellation()
            guard try shell(pinned + absent + "echo ready") == "ready\n" else { throw Problem.storage }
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
            // Link and unlink provide no-replace publication. Toybox mv -n can race.
            let publish = pinned + check + absent + """
                if ! ln -T \(part) \(target); then
                    \(absent)
                    exit 44
                fi
                [ ! -L \(target) ] && [ -f \(target) ] || exit 43
                [ "$(stat -c '%d:%i' \(target))" = "$(stat -c '%d:%i' \(part))" ] || exit 43
                stat -c %s \(target) || exit 43
                """
            guard try shell(publish) == "\(source.size)\n" else { throw Problem.verification }
            report("Final file verified · \(source.size) bytes")
        } catch {
            if !(await clean(started ? cleanup : pinned + "rmdir \(stage)")) { report("Temporary folder may remain on the handheld.") }
            throw error
        }
        if !(await clean(cleanup)) { report("Temporary folder may remain on the handheld.") }
        return destination
    }

    // Cancellation stops push, but shouldn't cancel the bounded cleanup command.
    private func clean(_ script: String) async -> Bool {
        await Task.detached { (try? shell(script)) != nil }.value
    }
}
