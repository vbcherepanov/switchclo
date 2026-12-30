import Foundation

public enum Launcher {
    public static func script(configDir: String?, workingDirectory: String, arguments: [String] = []) -> String {
        let environment = configDir.map { "export CLAUDE_CONFIG_DIR=\(ShellQuote.quote($0))" }
            ?? "unset CLAUDE_CONFIG_DIR"
        let folder = ShellQuote.quote(workingDirectory)
        let missing = ShellQuote.quote("SwitchCLO: folder not found, starting in your home folder")
        let extra = arguments.map { " " + ShellQuote.quote($0) }.joined()
        return """
        #!/bin/zsh
        \(environment)
        cd -- \(folder) || { print -r -- \(missing); cd }
        exec /bin/zsh -l -i -c 'exec claude "$@"' claude\(extra)

        """
    }

    /// Writes the launch script of a profile (mode 0700) and returns its URL.
    public static func write(
        profile: Profile, paths: AppPaths, folder: String? = nil, arguments: [String] = []
    ) throws -> URL {
        let folder = folder ?? profile.workingDirectory ?? paths.home.path
        let file = paths.launchFile(key: paths.key(of: profile))
        try FileManager.default.createDirectory(at: paths.launchDir, withIntermediateDirectories: true)
        try Data(script(configDir: profile.configDir, workingDirectory: folder, arguments: arguments).utf8).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        return file
    }
}
