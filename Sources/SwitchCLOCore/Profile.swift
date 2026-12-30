import CryptoKit
import Foundation

public struct Profile: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// Absolute path of the config directory. nil means the default `~/.claude`.
    public var configDir: String?
    public var workingDirectory: String?

    public init(id: UUID = UUID(), name: String, configDir: String?, workingDirectory: String? = nil) {
        self.id = id
        self.name = name
        self.configDir = configDir
        self.workingDirectory = workingDirectory
    }

    public var isDefault: Bool { configDir == nil }
}

public enum ProfileKey {
    public static let defaultKey = "default"
    private static let hexLength = 16

    /// Stable file-name key of a config directory. An unset or empty value, and an explicit
    /// path to `~/.claude`, both map to "default".
    public static func key(configDir: String?, home: URL) -> String {
        guard let path = normalizedPath(configDir) else { return defaultKey }
        let defaultPath = home.appendingPathComponent(".claude", isDirectory: true).standardizedFileURL.path
        if path == defaultPath { return defaultKey }
        let digest = SHA256.hash(data: Data(path.utf8))
        return String(digest.map { String(format: "%02x", $0) }.joined().prefix(hexLength))
    }

    public static func normalizedPath(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let expanded = (raw as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }
}
