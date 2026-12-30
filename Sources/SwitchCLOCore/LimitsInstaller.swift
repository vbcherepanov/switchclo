import Foundation

public enum InstallerError: LocalizedError, Equatable {
    case unreadableSettings(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableSettings(let reason):
            return "settings.json is not a valid JSON object, so it was left untouched: \(reason)"
        }
    }
}

/// Points a profile's `statusLine` at the hook and back, keeping every other key of settings.json.
public struct LimitsInstaller {
    private let paths: AppPaths
    private let fileManager = FileManager.default

    public init(paths: AppPaths) {
        self.paths = paths
    }

    public var hookCommand: String { ShellQuote.quote(paths.hookBinary.path) }

    public func isEnabled(_ profile: Profile) -> Bool {
        guard let (root, _) = try? loadSettings(paths.settingsFile(of: profile)) else { return false }
        return statusLineCommand(in: root) == hookCommand
    }

    public func enable(_ profile: Profile, now: Date = Date()) throws {
        let file = paths.settingsFile(of: profile)
        var (root, existed) = try loadSettings(file)
        let current = statusLineCommand(in: root)
        if current == hookCommand { return }

        if existed { try backup(file, now: now) }
        let chain = paths.chainFile(key: paths.key(of: profile))
        if let current, !current.isEmpty {
            try fileManager.createDirectory(at: paths.chainDir, withIntermediateDirectories: true)
            try Data(current.utf8).write(to: chain, options: .atomic)
        } else {
            try removeIfPresent(chain)
        }

        var statusLine = root["statusLine"] as? [String: Any] ?? [:]
        statusLine["type"] = "command"
        statusLine["command"] = hookCommand
        root["statusLine"] = statusLine
        try fileManager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writeSettings(root, to: file)
    }

    public func disable(_ profile: Profile, now: Date = Date()) throws {
        let file = paths.settingsFile(of: profile)
        let chain = paths.chainFile(key: paths.key(of: profile))
        var (root, existed) = try loadSettings(file)
        guard existed, statusLineCommand(in: root) == hookCommand else {
            try removeIfPresent(chain)
            return
        }

        try backup(file, now: now)
        let previous = (try? String(contentsOf: chain, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let previous, !previous.isEmpty {
            var statusLine = root["statusLine"] as? [String: Any] ?? [:]
            statusLine["command"] = previous
            root["statusLine"] = statusLine
        } else {
            root.removeValue(forKey: "statusLine")
        }
        try writeSettings(root, to: file)
        try removeIfPresent(chain)
    }

    private func statusLineCommand(in root: [String: Any]) -> String? {
        (root["statusLine"] as? [String: Any])?["command"] as? String
    }

    private func loadSettings(_ file: URL) throws -> ([String: Any], Bool) {
        guard fileManager.fileExists(atPath: file.path) else { return ([:], false) }
        do {
            let data = try Data(contentsOf: file)
            if data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) { return ([:], true) }
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw InstallerError.unreadableSettings("the top level is not an object")
            }
            return (root, true)
        } catch let error as InstallerError {
            throw error
        } catch {
            throw InstallerError.unreadableSettings(error.localizedDescription)
        }
    }

    private func writeSettings(_ root: [String: Any], to file: URL) throws {
        let permissions = (try? fileManager.attributesOfItem(atPath: file.path))?[.posixPermissions]
        let data = try JSONSerialization.data(
            withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        try data.write(to: file, options: .atomic)
        if let permissions {
            try fileManager.setAttributes([.posixPermissions: permissions], ofItemAtPath: file.path)
        }
    }

    private func backup(_ file: URL, now: Date) throws {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: now)
        var target = file.deletingLastPathComponent().appendingPathComponent("settings.json.switchclo-bak-\(stamp)")
        var counter = 1
        while fileManager.fileExists(atPath: target.path) {
            counter += 1
            target = file.deletingLastPathComponent()
                .appendingPathComponent("settings.json.switchclo-bak-\(stamp)-\(counter)")
        }
        try fileManager.copyItem(at: file, to: target)
    }

    private func removeIfPresent(_ url: URL) throws {
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
    }
}

public enum HookInstaller {
    /// Copies the bundled hook to its stable path when missing or different.
    public static func install(bundled: URL, paths: AppPaths) throws {
        let fileManager = FileManager.default
        let target = paths.hookBinary
        try fileManager.createDirectory(at: paths.binDir, withIntermediateDirectories: true)
        if fileManager.fileExists(atPath: target.path), fileManager.contentsEqual(atPath: bundled.path, andPath: target.path) {
            try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
            return
        }
        let temp = paths.binDir.appendingPathComponent("switchclo-hook.new")
        if fileManager.fileExists(atPath: temp.path) { try fileManager.removeItem(at: temp) }
        try fileManager.copyItem(at: bundled, to: temp)
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: temp.path)
        if fileManager.fileExists(atPath: target.path) {
            _ = try fileManager.replaceItemAt(target, withItemAt: temp)
        } else {
            try fileManager.moveItem(at: temp, to: target)
        }
    }
}
