import Foundation

public enum ProfileError: LocalizedError, Equatable {
    case emptyName
    case duplicateName(String)
    case duplicateDirectory(String)
    case notADirectory(String)
    case cannotRemoveDefault
    case unknownProfile
    case unreadableStore(String)

    public var errorDescription: String? {
        switch self {
        case .emptyName: return "The name is empty."
        case .duplicateName(let name): return "A profile named \"\(name)\" already exists."
        case .duplicateDirectory(let path): return "A profile already uses \(path)."
        case .notADirectory(let path): return "\(path) is not a folder."
        case .cannotRemoveDefault: return "The Main profile cannot be removed."
        case .unknownProfile: return "The profile no longer exists."
        case .unreadableStore(let reason): return "The profile list is unreadable: \(reason)"
        }
    }
}

public struct ProfileStore {
    public static let defaultName = "Main"

    private let paths: AppPaths
    private let fileManager = FileManager.default

    public init(paths: AppPaths) {
        self.paths = paths
    }

    /// Reads the list. On first launch it creates and saves the single default profile.
    /// A damaged file is reported, never overwritten.
    public func load() throws -> [Profile] {
        guard fileManager.fileExists(atPath: paths.profilesFile.path) else {
            let initial = [Profile(name: Self.defaultName, configDir: nil)]
            try save(initial)
            return initial
        }
        do {
            let data = try Data(contentsOf: paths.profilesFile)
            return try JSONDecoder().decode([Profile].self, from: data)
        } catch {
            throw ProfileError.unreadableStore(error.localizedDescription)
        }
    }

    public func save(_ profiles: [Profile]) throws {
        try fileManager.createDirectory(at: paths.support, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(profiles).write(to: paths.profilesFile, options: .atomic)
    }

    @discardableResult
    public func add(_ profile: Profile) throws -> [Profile] {
        var profiles = try load()
        let name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw ProfileError.emptyName }
        if profiles.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            throw ProfileError.duplicateName(name)
        }
        let key = paths.key(of: profile)
        if profiles.contains(where: { paths.key(of: $0) == key }) {
            throw ProfileError.duplicateDirectory(profile.configDir ?? paths.defaultConfigDir.path)
        }
        var added = profile
        added.name = name
        profiles.append(added)
        try save(profiles)
        return profiles
    }

    @discardableResult
    public func remove(id: UUID) throws -> [Profile] {
        var profiles = try load()
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { throw ProfileError.unknownProfile }
        if profiles[index].isDefault { throw ProfileError.cannotRemoveDefault }
        profiles.remove(at: index)
        try save(profiles)
        return profiles
    }

    @discardableResult
    public func setWorkingDirectory(_ path: String?, for id: UUID) throws -> [Profile] {
        var profiles = try load()
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { throw ProfileError.unknownProfile }
        profiles[index].workingDirectory = path
        try save(profiles)
        return profiles
    }
}
