import Foundation

public struct UsageWindow: Codable, Equatable, Sendable {
    public var usedPercentage: Double
    public var resetsAt: Date?

    public init(usedPercentage: Double, resetsAt: Date?) {
        self.usedPercentage = usedPercentage
        self.resetsAt = resetsAt
    }
}

public struct PresentedWindow: Equatable, Sendable {
    /// 0...100
    public let percentage: Double
    public let resetsAt: Date?
    /// The stored window ended after the snapshot was taken, so it is shown as empty.
    public let hasReset: Bool
}

/// One window with the key Claude Code gave it, ready for a row in the panel.
public struct NamedWindow: Equatable, Identifiable, Sendable {
    public let key: String
    public let window: PresentedWindow

    public var id: String { key }
    public var title: String { WindowTitle.long(key) }
    public var shortTitle: String { WindowTitle.short(key) }
}

public enum WindowTitle {
    private struct Period {
        let key: String
        let long: String
        let short: String
    }

    private static let periods = [
        Period(key: LimitKey.fiveHour, long: "5 hours", short: "5h"),
        Period(key: LimitKey.sevenDay, long: "7 days", short: "7d"),
    ]

    /// "seven_day" is "7 days", "seven_day_fable" is "7 days · Fable", an unknown key keeps its words.
    public static func long(_ key: String) -> String {
        title(key, separator: " · ", name: \.long)
    }

    public static func short(_ key: String) -> String {
        title(key, separator: " ", name: \.short)
    }

    private static func title(_ key: String, separator: String, name: KeyPath<Period, String>) -> String {
        for period in periods {
            if key == period.key { return period[keyPath: name] }
            let prefix = period.key + "_"
            if key.hasPrefix(prefix) {
                return period[keyPath: name] + separator + words(String(key.dropFirst(prefix.count)))
            }
        }
        return words(key)
    }

    private static func words(_ raw: String) -> String {
        let text = raw.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

public struct PresentedUsage: Equatable, Sendable {
    /// Only the windows the plan reports: 5 hours, 7 days, then the others by key.
    public let windows: [NamedWindow]
    public let capturedAt: Date

    public var fiveHour: PresentedWindow? { window(LimitKey.fiveHour) }
    public var sevenDay: PresentedWindow? { window(LimitKey.sevenDay) }
    public var highestPercentage: Double? { windows.map(\.window.percentage).max() }
    public var hasReset: Bool { windows.contains { $0.window.hasReset } }

    public func window(_ key: String) -> PresentedWindow? {
        windows.first { $0.key == key }?.window
    }
}

public struct UsageSnapshot: Codable, Equatable, Sendable {
    public var fiveHour: UsageWindow?
    public var sevenDay: UsageWindow?
    public var extra: [String: UsageWindow]
    public var reportedKeys: [String]
    public var capturedAt: Date

    private enum CodingKeys: String, CodingKey {
        case fiveHour, sevenDay, extra, reportedKeys, capturedAt
    }

    public init(
        fiveHour: UsageWindow?,
        sevenDay: UsageWindow?,
        extra: [String: UsageWindow] = [:],
        reportedKeys: [String] = [],
        capturedAt: Date
    ) {
        self.fiveHour = fiveHour
        self.sevenDay = sevenDay
        self.extra = extra
        self.reportedKeys = reportedKeys
        self.capturedAt = capturedAt
    }

    /// Files written by version 1.0.0 have no `extra` and no `reportedKeys`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fiveHour = try container.decodeIfPresent(UsageWindow.self, forKey: .fiveHour)
        sevenDay = try container.decodeIfPresent(UsageWindow.self, forKey: .sevenDay)
        extra = try container.decodeIfPresent([String: UsageWindow].self, forKey: .extra) ?? [:]
        reportedKeys = try container.decodeIfPresent([String].self, forKey: .reportedKeys) ?? []
        capturedAt = try container.decode(Date.self, forKey: .capturedAt)
    }

    /// A window missing from the new input keeps its last known value.
    public func merged(with input: StatusLineInput, at date: Date) -> UsageSnapshot {
        UsageSnapshot(
            fiveHour: input.fiveHour ?? fiveHour,
            sevenDay: input.sevenDay ?? sevenDay,
            extra: extra.merging(input.extra) { _, new in new },
            reportedKeys: input.reportedKeys.isEmpty ? reportedKeys : input.reportedKeys,
            capturedAt: date
        )
    }

    public static func from(_ input: StatusLineInput, at date: Date) -> UsageSnapshot {
        UsageSnapshot(
            fiveHour: input.fiveHour, sevenDay: input.sevenDay, extra: input.extra,
            reportedKeys: input.reportedKeys, capturedAt: date
        )
    }

    public func presented(now: Date) -> PresentedUsage {
        var windows: [NamedWindow] = []
        if let fiveHour { windows.append(NamedWindow(key: LimitKey.fiveHour, window: Self.present(fiveHour, now: now))) }
        if let sevenDay { windows.append(NamedWindow(key: LimitKey.sevenDay, window: Self.present(sevenDay, now: now))) }
        for key in extra.keys.sorted() {
            if let window = extra[key] { windows.append(NamedWindow(key: key, window: Self.present(window, now: now))) }
        }
        return PresentedUsage(windows: windows, capturedAt: capturedAt)
    }

    private static func present(_ window: UsageWindow, now: Date) -> PresentedWindow {
        if let end = window.resetsAt, end <= now {
            return PresentedWindow(percentage: 0, resetsAt: nil, hasReset: true)
        }
        let clamped = min(max(window.usedPercentage, 0), 100)
        return PresentedWindow(percentage: clamped, resetsAt: window.resetsAt, hasReset: false)
    }
}

public struct UsageStore {
    private let paths: AppPaths

    public init(paths: AppPaths) {
        self.paths = paths
    }

    public func read(key: String) -> UsageSnapshot? {
        guard let data = try? Data(contentsOf: paths.usageFile(key: key)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(UsageSnapshot.self, from: data)
    }

    public func write(_ snapshot: UsageSnapshot, key: String) throws {
        try FileManager.default.createDirectory(at: paths.usageDir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(snapshot).write(to: paths.usageFile(key: key), options: .atomic)
    }

    @discardableResult
    public func update(key: String, with input: StatusLineInput, at date: Date) throws -> UsageSnapshot {
        let next = read(key: key)?.merged(with: input, at: date) ?? UsageSnapshot.from(input, at: date)
        try write(next, key: key)
        return next
    }
}
