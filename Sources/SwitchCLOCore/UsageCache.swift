import Foundation

/// Limits that the live status line data does not carry, read from a file some status line
/// scripts keep in the config folder. SwitchCLO only reads this file: it never fetches it.
public struct CachedLimits: Equatable, Sendable {
    /// Windows by key, in the same key space as the live ones: "seven_day_fable".
    public var windows: [String: UsageWindow]
    public var fetchedAt: Date

    public init(windows: [String: UsageWindow], fetchedAt: Date) {
        self.windows = windows
        self.fetchedAt = fetchedAt
    }
}

public enum UsageCacheReader {
    public static let fileName = ".usage-cache.json"

    private static let groupKeys = ["session": LimitKey.fiveHour, "weekly": LimitKey.sevenDay]
    private static let wholePlanKinds: Set<String> = ["session", "weekly_all"]

    public static func file(configDir: URL) -> URL {
        configDir.appendingPathComponent(fileName)
    }

    /// Returns nil when the file is missing, unreadable or has no limit rows.
    public static func read(configDir: URL) -> CachedLimits? {
        let url = file(configDir: configDir)
        guard let data = try? Data(contentsOf: url),
              let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        else { return nil }
        let windows = parse(data)
        return windows.isEmpty ? nil : CachedLimits(windows: windows, fetchedAt: modified)
    }

    public static func parse(_ data: Data) -> [String: UsageWindow] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rows = root["limits"] as? [Any]
        else { return [:] }
        var windows: [String: UsageWindow] = [:]
        for case let row as [String: Any] in rows {
            guard let kind = row["kind"] as? String, let used = number(row["percent_precise"]) ?? number(row["percent"]),
                  used >= 0
            else { continue }
            windows[key(kind: kind, row: row)] = UsageWindow(usedPercentage: used, resetsAt: date(row["resets_at"]))
        }
        return windows
    }

    private static func key(kind: String, row: [String: Any]) -> String {
        let period = (row["group"] as? String).flatMap { groupKeys[$0] }
        if wholePlanKinds.contains(kind), let period { return period }
        let scope = slug(row["scope_key"] as? String) ?? slug(modelName(row)) ?? slug(kind) ?? kind
        return period.map { "\($0)_\(scope)" } ?? scope
    }

    private static func modelName(_ row: [String: Any]) -> String? {
        ((row["scope"] as? [String: Any])?["model"] as? [String: Any])?["display_name"] as? String
    }

    private static func slug(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let parts = raw.lowercased().split { !($0.isLetter || $0.isNumber) }
        return parts.isEmpty ? nil : parts.joined(separator: "_")
    }

    private static func number(_ raw: Any?) -> Double? {
        guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let value = number.doubleValue
        return value.isFinite ? value : nil
    }

    private static func date(_ raw: Any?) -> Date? {
        if let seconds = number(raw) { return Date(timeIntervalSince1970: seconds) }
        guard let text = raw as? String else { return nil }
        let plain = ISO8601DateFormatter()
        if let found = plain.date(from: text) { return found }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }
}

extension UsageSnapshot {
    /// Adds cached windows the live data does not have. Live values always win.
    public func adding(_ cached: CachedLimits?) -> UsageSnapshot {
        guard let cached else { return self }
        var result = self
        for (key, window) in cached.windows {
            switch key {
            case LimitKey.fiveHour, LimitKey.sevenDay:
                continue
            default:
                if result.extra[key] == nil { result.extra[key] = window }
            }
        }
        return result
    }

    /// For a profile with no live data yet: everything comes from the cached file.
    public static func from(_ cached: CachedLimits) -> UsageSnapshot {
        var extra = cached.windows
        let fiveHour = extra.removeValue(forKey: LimitKey.fiveHour)
        let sevenDay = extra.removeValue(forKey: LimitKey.sevenDay)
        return UsageSnapshot(fiveHour: fiveHour, sevenDay: sevenDay, extra: extra, capturedAt: cached.fetchedAt)
    }

    public static func combined(live: UsageSnapshot?, cached: CachedLimits?) -> UsageSnapshot? {
        if let live { return live.adding(cached) }
        return cached.map(UsageSnapshot.from)
    }
}
