import Foundation

public struct AppPaths: Sendable {
    public let home: URL
    public let support: URL

    public init(home: URL, support: URL) {
        self.home = home
        self.support = support
    }

    public static var live: AppPaths {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let support = home.appendingPathComponent("Library/Application Support/SwitchCLO", isDirectory: true)
        return AppPaths(home: home, support: support)
    }

    public var defaultConfigDir: URL { home.appendingPathComponent(".claude", isDirectory: true) }
    public var profilesRoot: URL { home.appendingPathComponent(".claude-profiles", isDirectory: true) }
    public var profilesFile: URL { support.appendingPathComponent("profiles.json") }
    public var usageDir: URL { support.appendingPathComponent("usage", isDirectory: true) }
    public var chainDir: URL { support.appendingPathComponent("chain", isDirectory: true) }
    public var launchDir: URL { support.appendingPathComponent("launch", isDirectory: true) }
    public var binDir: URL { support.appendingPathComponent("bin", isDirectory: true) }
    public var hookBinary: URL { binDir.appendingPathComponent("switchclo-hook") }
    public var shellHelper: URL { support.appendingPathComponent("shell.zsh") }
    public var bindingsFile: URL { support.appendingPathComponent("bindings.json") }
    public var preferencesFile: URL { support.appendingPathComponent("preferences.json") }
    public var sharedDir: URL { support.appendingPathComponent("shared", isDirectory: true) }
    public var sharedMCPFile: URL { sharedDir.appendingPathComponent("mcp.json") }

    public func configDir(of profile: Profile) -> URL {
        guard let path = profile.configDir else { return defaultConfigDir }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    public func accountFile(of profile: Profile) -> URL {
        if profile.configDir == nil {
            return home.appendingPathComponent(".claude.json")
        }
        return configDir(of: profile).appendingPathComponent(".claude.json")
    }

    public func settingsFile(of profile: Profile) -> URL {
        configDir(of: profile).appendingPathComponent("settings.json")
    }

    public func key(of profile: Profile) -> String {
        ProfileKey.key(configDir: profile.configDir, home: home)
    }

    public func usageFile(key: String) -> URL { usageDir.appendingPathComponent("\(key).json") }
    public func chainFile(key: String) -> URL { chainDir.appendingPathComponent("\(key).txt") }
    public func launchFile(key: String) -> URL { launchDir.appendingPathComponent("\(key).command") }
}
