import Foundation

public enum ShellQuote {
    /// Single-quoted form that is safe in sh and zsh for any characters.
    public static func quote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Double-quoted form for a path inside a `source "..."` line.
    public static func doubleQuote(_ text: String) -> String {
        var result = "\""
        for character in text {
            if "\\\"$`".contains(character) { result.append("\\") }
            result.append(character)
        }
        return result + "\""
    }
}
