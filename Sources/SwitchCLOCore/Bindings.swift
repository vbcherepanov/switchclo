import Foundation

/// A project folder that always starts with one profile.
public struct ProjectBinding: Codable, Equatable, Identifiable, Sendable {
    public var path: String
    public var profileID: UUID

    public var id: String { path }

    public init(path: String, profileID: UUID) {
        self.path = path
        self.profileID = profileID
    }
}

public enum BindingError: LocalizedError, Equatable {
    case unreadableStore(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableStore(let reason): return "The project list is unreadable: \(reason)"
        }
    }
}

public struct BindingStore {
    private let paths: AppPaths
    private let fileManager = FileManager.default

    public init(paths: AppPaths) {
        self.paths = paths
    }

    /// A damaged file is reported, never overwritten.
    public func load() throws -> [ProjectBinding] {
        guard fileManager.fileExists(atPath: paths.bindingsFile.path) else { return [] }
        do {
            return try JSONDecoder().decode([ProjectBinding].self, from: Data(contentsOf: paths.bindingsFile))
        } catch {
            throw BindingError.unreadableStore(error.localizedDescription)
        }
    }

    public func save(_ bindings: [ProjectBinding]) throws {
        try fileManager.createDirectory(at: paths.support, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(bindings.sorted { $0.path < $1.path }).write(to: paths.bindingsFile, options: .atomic)
    }

    /// One folder has one profile: binding it again moves it.
    @discardableResult
    public func bind(_ folder: String, to profileID: UUID) throws -> [ProjectBinding] {
        let path = ProfileKey.normalizedPath(folder) ?? folder
        var bindings = try load().filter { $0.path != path }
        bindings.append(ProjectBinding(path: path, profileID: profileID))
        try save(bindings)
        return try load()
    }

    @discardableResult
    public func unbind(_ folder: String) throws -> [ProjectBinding] {
        let path = ProfileKey.normalizedPath(folder) ?? folder
        try save(try load().filter { $0.path != path })
        return try load()
    }

    /// Drops bindings of profiles that are gone.
    @discardableResult
    public func prune(keeping profiles: [Profile]) throws -> [ProjectBinding] {
        let known = Set(profiles.map(\.id))
        let all = try load()
        let kept = all.filter { known.contains($0.profileID) }
        if kept.count != all.count { try save(kept) }
        return kept
    }
}

public enum BindingResolver {
    /// The binding whose folder is `directory` or its nearest parent.
    public static func resolve(_ directory: String, in bindings: [ProjectBinding]) -> ProjectBinding? {
        let path = ProfileKey.normalizedPath(directory) ?? directory
        return bindings
            .filter { path == $0.path || path.hasPrefix($0.path.hasSuffix("/") ? $0.path : $0.path + "/") }
            .max { $0.path.count < $1.path.count }
    }
}
