import Foundation

public struct AccountInfo: Equatable, Sendable {
    public let email: String
    public let displayName: String?
    public let planName: String?
    public let organizationName: String?
}

public enum AccountState: Equatable, Sendable {
    case loggedIn(AccountInfo)
    case notLoggedIn
    case fileMissing
    case unreadable
}

public enum AccountReader {
    /// Reads only the `oauthAccount` description from the account file. No token is looked at.
    public static func read(_ file: URL) -> AccountState {
        guard FileManager.default.fileExists(atPath: file.path) else { return .fileMissing }
        guard let data = try? Data(contentsOf: file),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return .unreadable }
        guard let account = root["oauthAccount"] as? [String: Any],
              let email = nonEmpty(account["emailAddress"])
        else { return .notLoggedIn }
        return .loggedIn(AccountInfo(
            email: email,
            displayName: nonEmpty(account["displayName"]),
            planName: nonEmpty(account["planDisplayName"]),
            organizationName: nonEmpty(account["organizationName"])
        ))
    }

    private static func nonEmpty(_ value: Any?) -> String? {
        guard let text = value as? String, !text.isEmpty else { return nil }
        return text
    }
}
