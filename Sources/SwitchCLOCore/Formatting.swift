import Foundation

public enum Formatting {
    private static let minute: TimeInterval = 60
    private static let hour: TimeInterval = 3600
    private static let day: TimeInterval = 86400

    public static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
    }

    public static func resetsIn(_ date: Date, now: Date) -> String {
        let left = date.timeIntervalSince(now)
        guard left >= minute else { return "less than a minute" }
        let days = Int(left / day)
        let hours = Int(left.truncatingRemainder(dividingBy: day) / hour)
        let minutes = Int(left.truncatingRemainder(dividingBy: hour) / minute)
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }

    public static func updatedAgo(_ date: Date, now: Date) -> String {
        let passed = max(0, now.timeIntervalSince(date))
        if passed < minute { return "just now" }
        if passed < hour { return "\(Int(passed / minute)) min ago" }
        if passed < day { return "\(Int(passed / hour)) h ago" }
        return "\(Int(passed / day)) d ago"
    }
}
