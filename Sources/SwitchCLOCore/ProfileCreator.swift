import Foundation

public enum SharedItem: String, CaseIterable, Sendable {
    case claudeMd = "CLAUDE.md"
    case rules
    case skills
    case agents
    case commands
    case hooks
    case plugins
    case keybindings = "keybindings.json"
}

public enum Slug {
    /// Lowercase ASCII letters, digits and single dashes. "profile" when nothing is left.
    public static func make(_ name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var result = ""
        var pendingDash = false
        for scalar in folded.lowercased().unicodeScalars {
            let isAllowed = (scalar.value >= 0x61 && scalar.value <= 0x7A) || (scalar.value >= 0x30 && scalar.value <= 0x39)
            if isAllowed {
                if pendingDash, !result.isEmpty { result.append("-") }
                pendingDash = false
                result.unicodeScalars.append(scalar)
            } else {
                pendingDash = true
            }
        }
        return result.isEmpty ? "profile" : result
    }

    public static func unique(_ base: String, taken: Set<String>) -> String {
        guard taken.contains(base) else { return base }
        var counter = 2
        while taken.contains("\(base)-\(counter)") { counter += 1 }
        return "\(base)-\(counter)"
    }
}

public struct ProfileCreator {
    private let paths: AppPaths
    private let fileManager = FileManager.default

    public init(paths: AppPaths) {
        self.paths = paths
    }

    public func linkableItems() -> [SharedItem] {
        SharedItem.allCases.filter {
            fileManager.fileExists(atPath: paths.defaultConfigDir.appendingPathComponent($0.rawValue).path)
        }
    }

    /// Creates `~/.claude-profiles/<slug>` (mode 0700) and the chosen symlinks. The caller adds the result to the store.
    public func create(name: String, links: [SharedItem]) throws -> Profile {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ProfileError.emptyName }
        let directory = try freshDirectory(slug: Slug.make(trimmed))
        for item in links {
            let source = paths.defaultConfigDir.appendingPathComponent(item.rawValue)
            guard fileManager.fileExists(atPath: source.path) else { continue }
            try fileManager.createSymbolicLink(at: directory.appendingPathComponent(item.rawValue), withDestinationURL: source)
        }
        return Profile(name: trimmed, configDir: directory.path)
    }

    public func existing(name: String, directory: URL) throws -> Profile {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ProfileError.notADirectory(directory.path)
        }
        let path = ProfileKey.normalizedPath(directory.path) ?? directory.path
        return Profile(name: name, configDir: path)
    }

    private func freshDirectory(slug: String) throws -> URL {
        try fileManager.createDirectory(
            at: paths.profilesRoot, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        var taken = Set<String>()
        if let names = try? fileManager.contentsOfDirectory(atPath: paths.profilesRoot.path) {
            taken = Set(names)
        }
        let directory = paths.profilesRoot.appendingPathComponent(Slug.unique(slug, taken: taken), isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return directory
    }
}
