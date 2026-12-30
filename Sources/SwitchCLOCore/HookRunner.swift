import Foundation

public struct HookResult {
    public let output: Data
    public let exitCode: Int32
    /// A problem that did not stop the hook, for stderr.
    public let warning: String?
}

public struct HookRunner {
    private let paths: AppPaths
    private let environment: [String: String]
    private let now: () -> Date

    public init(paths: AppPaths, environment: [String: String], now: @escaping () -> Date = Date.init) {
        self.paths = paths
        self.environment = environment
        self.now = now
    }

    public func run(input: Data) -> HookResult {
        let key = ProfileKey.key(configDir: environment["CLAUDE_CONFIG_DIR"], home: paths.home)
        let parsed = StatusLineInput.parse(input)
        let store = UsageStore(paths: paths)
        var warnings: [String] = []

        if let parsed, parsed.hasLimits {
            do {
                try store.update(key: key, with: parsed, at: now())
            } catch {
                warnings.append("could not save usage: \(error.localizedDescription)")
            }
        }

        if let chain = chain(key: key) {
            do {
                let result = try runChain(chain.command, input: input, borrowed: chain.borrowed)
                return HookResult(output: result.output, exitCode: result.exitCode, warning: join(warnings))
            } catch {
                warnings.append("could not run the previous status line: \(error.localizedDescription)")
            }
        }

        let line = defaultLine(model: parsed?.modelName, snapshot: store.read(key: key))
        return HookResult(output: Data((line + "\n").utf8), exitCode: 0, warning: join(warnings))
    }

    private func join(_ warnings: [String]) -> String? {
        warnings.isEmpty ? nil : warnings.joined(separator: "; ")
    }

    /// A profile that shares Main's settings has no status line of its own, so it borrows Main's.
    private func chain(key: String) -> (command: String, borrowed: Bool)? {
        if let own = chainCommand(key: key) { return (own, false) }
        guard key != ProfileKey.defaultKey, PreferencesStore(paths: paths).load().sharedEnvironment,
              let main = chainCommand(key: ProfileKey.defaultKey)
        else { return nil }
        return (main, true)
    }

    private func chainCommand(key: String) -> String? {
        guard let text = try? String(contentsOf: paths.chainFile(key: key), encoding: .utf8) else { return nil }
        let command = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return command.isEmpty ? nil : command
    }

    private func defaultLine(model: String?, snapshot: UsageSnapshot?) -> String {
        var parts: [String] = []
        if let model { parts.append(model) }
        if let usage = snapshot?.presented(now: now()) {
            for entry in usage.windows {
                parts.append("\(entry.shortTitle) \(Formatting.percent(entry.window.percentage))")
            }
        }
        return parts.joined(separator: " · ")
    }

    /// Tells a borrowed status line script not to show account data: it would be Main's.
    public static let borrowedEnvironment = ["SWITCHCLO_BORROWED": "1", "STATUSLINE_USAGE_LIMITS": "0"]

    private func runChain(_ command: String, input: Data, borrowed: Bool) throws -> (output: Data, exitCode: Int32) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        if borrowed {
            process.environment = ProcessInfo.processInfo.environment.merging(Self.borrowedEnvironment) { _, new in new }
        }
        let stdin = Pipe()
        let stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        // A chained command may exit without reading stdin; a write then fails instead of raising SIGPIPE.
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try process.run()

        let writer = DispatchQueue(label: "switchclo.hook.stdin")
        writer.async {
            // Ignoring a failed write is intended: the chained command may not read its input.
            try? stdin.fileHandleForWriting.write(contentsOf: input)
            try? stdin.fileHandleForWriting.close()
        }
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (output, process.terminationStatus)
    }
}
