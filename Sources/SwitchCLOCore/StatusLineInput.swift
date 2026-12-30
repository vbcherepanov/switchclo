import Foundation

public enum LimitKey {
    public static let fiveHour = "five_hour"
    public static let sevenDay = "seven_day"
}

public struct StatusLineInput: Equatable, Sendable {
    public var fiveHour: UsageWindow?
    public var sevenDay: UsageWindow?
    /// Every other window Claude Code reported under `rate_limits`, by its key. Plans differ in
    /// which windows they have, so unknown ones are kept instead of dropped.
    public var extra: [String: UsageWindow]
    /// All key names seen under `rate_limits`, sorted. Names only, for diagnostics.
    public var reportedKeys: [String]
    public var modelName: String?

    public var hasLimits: Bool { fiveHour != nil || sevenDay != nil || !extra.isEmpty }

    public init(
        fiveHour: UsageWindow? = nil,
        sevenDay: UsageWindow? = nil,
        extra: [String: UsageWindow] = [:],
        reportedKeys: [String] = [],
        modelName: String? = nil
    ) {
        self.fiveHour = fiveHour
        self.sevenDay = sevenDay
        self.extra = extra
        self.reportedKeys = reportedKeys
        self.modelName = modelName
    }

    /// Returns nil when the data is not a JSON object.
    public static func parse(_ data: Data) -> StatusLineInput? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let limits = root["rate_limits"] as? [String: Any] ?? [:]
        let model = (root["model"] as? [String: Any])?["display_name"] as? String
        var extra: [String: UsageWindow] = [:]
        for (key, raw) in limits where key != LimitKey.fiveHour && key != LimitKey.sevenDay {
            if let found = window(raw) { extra[key] = found }
        }
        return StatusLineInput(
            fiveHour: window(limits[LimitKey.fiveHour]),
            sevenDay: window(limits[LimitKey.sevenDay]),
            extra: extra,
            reportedKeys: limits.keys.sorted(),
            modelName: (model?.isEmpty == false) ? model : nil
        )
    }

    private static func window(_ raw: Any?) -> UsageWindow? {
        guard let object = raw as? [String: Any],
              let used = number(object["used_percentage"]), used >= 0
        else { return nil }
        let reset = number(object["resets_at"]).map { Date(timeIntervalSince1970: $0) }
        return UsageWindow(usedPercentage: used, resetsAt: reset)
    }

    private static func number(_ raw: Any?) -> Double? {
        guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let value = number.doubleValue
        return value.isFinite ? value : nil
    }
}
