import Foundation

public struct Preferences: Codable, Equatable, Sendable {
    /// Other profiles start with the settings, hooks, MCP servers and memory of Main.
    public var sharedEnvironment: Bool

    public init(sharedEnvironment: Bool = false) {
        self.sharedEnvironment = sharedEnvironment
    }
}

public struct PreferencesStore {
    private let paths: AppPaths

    public init(paths: AppPaths) {
        self.paths = paths
    }

    /// A missing or damaged file means the defaults: nothing is shared.
    public func load() -> Preferences {
        guard let data = try? Data(contentsOf: paths.preferencesFile),
              let found = try? JSONDecoder().decode(Preferences.self, from: data)
        else { return Preferences() }
        return found
    }

    public func save(_ preferences: Preferences) throws {
        try FileManager.default.createDirectory(at: paths.support, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(preferences).write(to: paths.preferencesFile, options: .atomic)
    }
}

public enum SharedError: LocalizedError, Equatable {
    case unreadableAccountFile(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableAccountFile(let reason): return "Could not read the MCP servers of Main: \(reason)"
        }
    }
}

/// Keeps a copy of Main's user-level MCP servers in a file other profiles load with `--mcp-config`.
/// Claude Code stores them inside `.claude.json` next to the account, so that file cannot be shared.
public struct SharedMCP {
    private let paths: AppPaths
    private let fileManager = FileManager.default

    public init(paths: AppPaths) {
        self.paths = paths
    }

    /// Rewrites the shared file when the servers changed. Returns the number of servers.
    @discardableResult
    public func sync() throws -> Int {
        let source = paths.home.appendingPathComponent(".claude.json")
        var servers: [String: Any] = [:]
        if fileManager.fileExists(atPath: source.path) {
            do {
                let root = try JSONSerialization.jsonObject(with: Data(contentsOf: source)) as? [String: Any]
                servers = root?["mcpServers"] as? [String: Any] ?? [:]
            } catch {
                throw SharedError.unreadableAccountFile(error.localizedDescription)
            }
        }
        let data = try JSONSerialization.data(
            withJSONObject: ["mcpServers": servers], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        let target = paths.sharedMCPFile
        if (try? Data(contentsOf: target)) != data {
            try fileManager.createDirectory(
                at: paths.sharedDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            try data.write(to: target, options: .atomic)
        }
        // Server definitions can hold API keys.
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        return servers.count
    }

    public func remove() throws {
        if fileManager.fileExists(atPath: paths.sharedMCPFile.path) {
            try fileManager.removeItem(at: paths.sharedMCPFile)
        }
    }
}

public enum MemoryLinkResult: Equatable, Sendable {
    case linked
    case alreadyLinked
    /// The profile already has its own memory folder for this project. It is left alone.
    case keptOwn
    case skipped
}

/// Claude Code keeps a project's memory in `<config dir>/projects/<project>/memory` and its
/// session transcripts next to it. Linking only `memory` shares the memory and keeps sessions apart.
public struct MemoryLinker {
    /// Longer names are shortened by Claude Code with a hash this app does not reproduce.
    public static let maxNameLength = 200

    private let paths: AppPaths
    private let fileManager = FileManager.default

    public init(paths: AppPaths) {
        self.paths = paths
    }

    /// The folder name Claude Code gives a working directory: every character but ASCII
    /// letters and digits becomes a dash.
    public static func projectName(_ directory: String) -> String {
        String(directory.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
    }

    public func link(profile: Profile, workingDirectory: String) throws -> MemoryLinkResult {
        guard !profile.isDefault else { return .skipped }
        let name = Self.projectName(workingDirectory)
        guard name.count <= Self.maxNameLength else { return .skipped }
        let target = paths.defaultConfigDir.appendingPathComponent("projects/\(name)/memory", isDirectory: true)
        let project = paths.configDir(of: profile).appendingPathComponent("projects/\(name)", isDirectory: true)
        let link = project.appendingPathComponent("memory")

        if let destination = try? fileManager.destinationOfSymbolicLink(atPath: link.path) {
            return destination == target.path ? .alreadyLinked : .keptOwn
        }
        if fileManager.fileExists(atPath: link.path) { return .keptOwn }
        try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: project, withIntermediateDirectories: true)
        try fileManager.createSymbolicLink(atPath: link.path, withDestinationPath: target.path)
        return .linked
    }
}

/// What a profile other than Main gets on its command line when the environment is shared.
public struct SharedLaunch: Equatable, Sendable {
    public let settingsFile: String
    public let mcpFile: String
    public let mainProjects: String

    public init(paths: AppPaths) {
        settingsFile = paths.defaultConfigDir.appendingPathComponent("settings.json").path
        mcpFile = paths.sharedMCPFile.path
        mainProjects = paths.defaultConfigDir.appendingPathComponent("projects", isDirectory: true).path
    }

    /// Only files that exist are passed: Claude Code stops on a missing one.
    public func arguments(fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> [String] {
        var arguments: [String] = []
        if fileExists(settingsFile) { arguments += ["--settings", settingsFile] }
        if fileExists(mcpFile) { arguments += ["--mcp-config", mcpFile] }
        return arguments
    }
}
