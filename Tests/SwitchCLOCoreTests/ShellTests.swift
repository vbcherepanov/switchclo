import XCTest
@testable import SwitchCLOCore

final class ShellTests: TempTestCase {
    private func shellOutput(_ command: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", command]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    func testQuoteRoundTripsThroughRealShell() throws {
        let samples = ["plain", "with space", "it's", "a'b'c", "quote\"dq", "$HOME `x` \\n", "Папка Ünï ✓", "multi\nline", ""]
        for sample in samples {
            XCTAssertEqual(try shellOutput("printf %s \(ShellQuote.quote(sample))"), sample)
        }
        XCTAssertEqual(ShellQuote.quote("it's"), "'it'\\''s'")
    }

    func testDoubleQuote() throws {
        let sample = "/a b/\"c\"/$d/`e`/\\f"
        XCTAssertEqual(try shellOutput("printf %s \(ShellQuote.doubleQuote(sample))"), sample)
    }

    func testLauncherScriptText() {
        let text = Launcher.script(configDir: "/Users/x/.claude-profiles/it's work", workingDirectory: "/Users/x/Проект 1")
        XCTAssertTrue(text.hasPrefix("#!/bin/zsh\n"))
        XCTAssertTrue(text.contains("export CLAUDE_CONFIG_DIR='/Users/x/.claude-profiles/it'\\''s work'\n"))
        XCTAssertTrue(text.contains("cd -- '/Users/x/Проект 1' ||"))
        XCTAssertTrue(text.contains("exec /bin/zsh -l -i -c 'exec claude \"$@\"' claude\n"))
        let shared = Launcher.script(configDir: "/c", workingDirectory: "/tmp", arguments: ["--settings", "/a b/it's.json"])
        XCTAssertTrue(shared.contains("' claude '--settings' '/a b/it'\\''s.json'\n"))
        let main = Launcher.script(configDir: nil, workingDirectory: "/tmp")
        XCTAssertTrue(main.contains("unset CLAUDE_CONFIG_DIR\n"))
        XCTAssertFalse(main.contains("export CLAUDE_CONFIG_DIR"))
    }

    func testLauncherFileModeAndEnvironment() throws {
        let work = root.appendingPathComponent("w o'rk Ü", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let profile = Profile(name: "T", configDir: "/tmp/cfg dir/it's", workingDirectory: work.path)
        let file = try Launcher.write(profile: profile, paths: paths)
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o700)
        XCTAssertEqual(file.lastPathComponent, "\(paths.key(of: profile)).command")
        // Run the script with a fake `claude` that prints what it sees.
        let bin = root.appendingPathComponent("fakebin")
        try write("#!/bin/sh\nprintf '%s|%s' \"$CLAUDE_CONFIG_DIR\" \"$PWD\"\n", to: bin.appendingPathComponent("claude"))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appendingPathComponent("claude").path)
        let script = try String(contentsOf: file, encoding: .utf8)
            .replacingOccurrences(of: "exec /bin/zsh -l -i -c 'exec claude \"$@\"' claude", with: "PATH=\(ShellQuote.quote(bin.path)):$PATH exec claude")
        let output = try shellOutput(script)
        let expectedDir = work.resolvingSymlinksInPath().path
        XCTAssertEqual(output, "/tmp/cfg dir/it's|\(expectedDir)")
    }

    func testLauncherDefaultProfileUsesHomeWhenNoFolder() throws {
        let file = try Launcher.write(profile: Profile(name: "Main", configDir: nil), paths: paths)
        let text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(text.contains("cd -- \(ShellQuote.quote(paths.home.path))"))
    }

    func testShellHelperTextAndSyntax() throws {
        let profiles = [
            Profile(name: "Main", configDir: nil),
            Profile(name: "Work", configDir: "/Users/x/.claude-profiles/it's"),
            Profile(name: "work", configDir: "/Users/x/second"),
            Profile(name: "Рабочий", configDir: "/Users/x/ru"),
        ]
        let text = ShellHelper.script(for: profiles, home: URL(fileURLWithPath: "/Users/x"))
        XCTAssertTrue(text.contains("clo() {"))
        XCTAssertTrue(text.contains("'main')"))
        XCTAssertTrue(text.contains("'work')"))
        XCTAssertTrue(text.contains("'work-2')"))
        XCTAssertTrue(text.contains("'profile')"))
        XCTAssertTrue(text.contains("unset CLAUDE_CONFIG_DIR; command claude"))
        XCTAssertTrue(text.contains("export CLAUDE_CONFIG_DIR='/Users/x/.claude-profiles/it'\\''s'"))
        try write(text, to: paths.support.appendingPathComponent("check.zsh"))
        XCTAssertEqual(try shellOutput("zsh -n \(ShellQuote.quote(paths.support.appendingPathComponent("check.zsh").path)) && printf ok"), "ok")
    }

    func testShellHelperRunsProfiles() throws {
        let bin = root.appendingPathComponent("fakebin")
        let claude = bin.appendingPathComponent("claude")
        try write("#!/bin/sh\nprintf '%s:%s' \"${CLAUDE_CONFIG_DIR-unset}\" \"$*\"\n", to: claude)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: claude.path)
        let profiles = [Profile(name: "Main", configDir: nil), Profile(name: "Work", configDir: "/tmp/a b")]
        try ShellHelper.write(profiles: profiles, paths: paths)
        let prefix = "PATH=\(ShellQuote.quote(bin.path)):$PATH; export CLAUDE_CONFIG_DIR=/leak; source \(ShellQuote.quote(paths.shellHelper.path)); "
        XCTAssertEqual(try shellOutput(prefix + "clo work --resume x"), "/tmp/a b:--resume x")
        XCTAssertEqual(try shellOutput(prefix + "clo MAIN -p hi"), "unset:-p hi")
        XCTAssertTrue(try shellOutput(prefix + "clo --list").contains("work  (/tmp/a b)"))
        XCTAssertEqual(try shellOutput(prefix + "clo"), "unset:")
        XCTAssertEqual(try shellOutput(prefix + "clo 'fix the bug' -p"), "unset:fix the bug -p")
    }

    func testShellHelperPicksProfileByFolder() throws {
        let bin = root.appendingPathComponent("fakebin")
        let claude = bin.appendingPathComponent("claude")
        try write("#!/bin/sh\nprintf '%s:%s' \"${CLAUDE_CONFIG_DIR-unset}\" \"$*\"\n", to: claude)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: claude.path)
        let base = root.resolvingSymlinksInPath()
        let outer = base.appendingPathComponent("pro ject's", isDirectory: true)
        let inner = outer.appendingPathComponent("sub/inner", isDirectory: true)
        let sibling = base.appendingPathComponent("pro ject's2", isDirectory: true)
        for folder in [inner, sibling] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        let work = Profile(name: "Work", configDir: "/tmp/w")
        let home = Profile(name: "Home", configDir: "/tmp/h")
        let profiles = [Profile(name: "Main", configDir: nil), work, home]
        let bindings = [ProjectBinding(path: outer.path, profileID: work.id), ProjectBinding(path: inner.path, profileID: home.id), ProjectBinding(path: "/gone", profileID: UUID())]
        try ShellHelper.write(profiles: profiles, paths: paths, bindings: bindings)
        let source = "PATH=\(ShellQuote.quote(bin.path)):$PATH; source \(ShellQuote.quote(paths.shellHelper.path)); "
        func run(in folder: URL, _ command: String) throws -> String {
            try shellOutput(source + "cd \(ShellQuote.quote(folder.path)) && " + command)
        }
        XCTAssertEqual(try run(in: outer, "clo"), "/tmp/w:")
        XCTAssertEqual(try run(in: outer.appendingPathComponent("sub"), "clo --resume"), "/tmp/w:--resume")
        XCTAssertEqual(try run(in: inner, "clo"), "/tmp/h:")
        XCTAssertEqual(try run(in: sibling, "clo"), "unset:")
        XCTAssertEqual(try run(in: inner, "clo main"), "unset:")
        let list = try run(in: base, "clo --list")
        XCTAssertTrue(list.contains("\(outer.path)  ->  work"))
        XCTAssertFalse(list.contains("/gone"))
    }

    func testShellHelperSharedEnvironment() throws {
        let bin = root.appendingPathComponent("fakebin")
        let claude = bin.appendingPathComponent("claude")
        try write("#!/bin/sh\nprintf '%s|' \"$@\"\n", to: claude)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: claude.path)
        let config = root.resolvingSymlinksInPath().appendingPathComponent("cfg w", isDirectory: true)
        let project = root.resolvingSymlinksInPath().appendingPathComponent("Про ект.1", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let work = Profile(name: "Work", configDir: config.path)
        let shared = SharedLaunch(paths: paths)
        try ShellHelper.write(profiles: [Profile(name: "Main", configDir: nil), work], paths: paths, shared: shared)
        let source = "PATH=\(ShellQuote.quote(bin.path)):$PATH; source \(ShellQuote.quote(paths.shellHelper.path)); cd \(ShellQuote.quote(project.path)) && "

        // Neither file exists yet: nothing is added, the memory link is still made.
        XCTAssertEqual(try shellOutput(source + "clo work -p"), "-p|")
        let name = MemoryLinker.projectName(project.path)
        let link = config.appendingPathComponent("projects/\(name)/memory")
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), "\(shared.mainProjects)/\(name)/memory")

        try write("{}", to: URL(fileURLWithPath: shared.settingsFile))
        try write("{}", to: URL(fileURLWithPath: shared.mcpFile))
        XCTAssertEqual(try shellOutput(source + "clo work -p"), "-p|--settings|\(shared.settingsFile)|--mcp-config|\(shared.mcpFile)|")
        XCTAssertEqual(try shellOutput(source + "clo main -p"), "-p|")
        XCTAssertEqual(try shellOutput(source + "clo work; print -r -- ${_clo_extra-none}"), "--settings|\(shared.settingsFile)|--mcp-config|\(shared.mcpFile)|none\n")
    }

    func testSourceLine() {
        XCTAssertEqual(ShellHelper.sourceLine(paths: paths), "source \"\(paths.shellHelper.path)\"")
    }
}
