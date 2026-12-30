import XCTest
@testable import SwitchCLOCore

final class SharedTests: TempTestCase {
    func testBindingsMoveResolveAndPrune() throws {
        let store = BindingStore(paths: paths)
        XCTAssertEqual(try store.load(), [])
        let work = customProfile("Work")
        let home = customProfile("Home")
        try store.bind("/p/app/", to: work.id)
        try store.bind("/p/app/inner", to: home.id)
        var all = try store.bind("/p/app", to: home.id)
        XCTAssertEqual(all.map(\.path), ["/p/app", "/p/app/inner"])
        XCTAssertEqual(all.first?.profileID, home.id)

        try store.bind("/p/app", to: work.id)
        all = try store.load()
        XCTAssertEqual(BindingResolver.resolve("/p/app/src/x", in: all)?.profileID, work.id)
        XCTAssertEqual(BindingResolver.resolve("/p/app/inner/y", in: all)?.profileID, home.id)
        XCTAssertEqual(BindingResolver.resolve("/p/app", in: all)?.profileID, work.id)
        XCTAssertNil(BindingResolver.resolve("/p/application", in: all))
        XCTAssertNil(BindingResolver.resolve("/p", in: all))

        XCTAssertEqual(try store.prune(keeping: [work]).map(\.path), ["/p/app"])
        XCTAssertEqual(try store.unbind("/p/app/"), [])
    }

    func testDamagedBindingsAreReported() throws {
        try write("garbage", to: paths.bindingsFile)
        XCTAssertThrowsError(try BindingStore(paths: paths).load())
        XCTAssertEqual(try String(contentsOf: paths.bindingsFile, encoding: .utf8), "garbage")
    }

    func testPreferences() throws {
        let store = PreferencesStore(paths: paths)
        XCTAssertFalse(store.load().sharedEnvironment)
        try store.save(Preferences(sharedEnvironment: true))
        XCTAssertTrue(store.load().sharedEnvironment)
        try write("garbage", to: paths.preferencesFile)
        XCTAssertFalse(store.load().sharedEnvironment)
    }

    func testSharedMCPCopiesOnlyServers() throws {
        let shared = SharedMCP(paths: paths)
        XCTAssertEqual(try shared.sync(), 0)
        XCTAssertEqual(try readJSON(paths.sharedMCPFile)["mcpServers"] as? [String: String], [:])

        let account = paths.home.appendingPathComponent(".claude.json")
        try write(#"{"oauthAccount":{"emailAddress":"a@b.c"},"mcpServers":{"mem":{"command":"/bin/mem","env":{"KEY":"v"}}},"projects":{}}"#, to: account)
        XCTAssertEqual(try shared.sync(), 1)
        let root = try readJSON(paths.sharedMCPFile)
        XCTAssertEqual(Array(root.keys), ["mcpServers"])
        XCTAssertNotNil((root["mcpServers"] as? [String: Any])?["mem"])
        let mode = try FileManager.default.attributesOfItem(atPath: paths.sharedMCPFile.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)

        let before = try FileManager.default.attributesOfItem(atPath: paths.sharedMCPFile.path)[.modificationDate] as? Date
        XCTAssertEqual(try shared.sync(), 1)
        let after = try FileManager.default.attributesOfItem(atPath: paths.sharedMCPFile.path)[.modificationDate] as? Date
        XCTAssertEqual(before, after)

        try write("garbage", to: account)
        XCTAssertThrowsError(try shared.sync())
        XCTAssertNotNil((try readJSON(paths.sharedMCPFile)["mcpServers"] as? [String: Any])?["mem"])
        try shared.remove()
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.sharedMCPFile.path))
        try shared.remove()
    }

    func testProjectName() {
        XCTAssertEqual(MemoryLinker.projectName("/Users/x/Documents/IMMIGRATION"), "-Users-x-Documents-IMMIGRATION")
        XCTAssertEqual(MemoryLinker.projectName("/a b/c_d.e/Проект1"), "-a-b-c-d-e-------1")
    }

    func testMemoryLink() throws {
        let linker = MemoryLinker(paths: paths)
        let work = customProfile()
        let folder = "/p/my app"
        let target = paths.defaultConfigDir.appendingPathComponent("projects/-p-my-app/memory")
        let link = paths.configDir(of: work).appendingPathComponent("projects/-p-my-app/memory")

        XCTAssertEqual(try linker.link(profile: Profile(name: "Main", configDir: nil), workingDirectory: folder), .skipped)
        XCTAssertEqual(try linker.link(profile: work, workingDirectory: folder), .linked)
        XCTAssertEqual(try linker.link(profile: work, workingDirectory: folder), .alreadyLinked)
        try write("note", to: link.appendingPathComponent("MEMORY.md"))
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("MEMORY.md"), encoding: .utf8), "note")

        // A profile that already has its own memory keeps it.
        let own = paths.configDir(of: work).appendingPathComponent("projects/-p-other/memory/MEMORY.md")
        try write("mine", to: own)
        XCTAssertEqual(try linker.link(profile: work, workingDirectory: "/p/other"), .keptOwn)
        XCTAssertEqual(try String(contentsOf: own, encoding: .utf8), "mine")

        let long = "/" + String(repeating: "a", count: MemoryLinker.maxNameLength)
        XCTAssertEqual(try linker.link(profile: work, workingDirectory: long), .skipped)
    }

    func testSharedLaunchArguments() {
        let shared = SharedLaunch(paths: paths)
        XCTAssertEqual(shared.arguments(fileExists: { _ in false }), [])
        XCTAssertEqual(shared.arguments(fileExists: { $0 == shared.mcpFile }), ["--mcp-config", shared.mcpFile])
        XCTAssertEqual(shared.arguments(fileExists: { _ in true }), ["--settings", shared.settingsFile, "--mcp-config", shared.mcpFile])
        XCTAssertTrue(shared.settingsFile.hasSuffix("/.claude/settings.json"))
    }

    func testHookBorrowsMainStatusLineOnlyWhenShared() throws {
        let work = customProfile()
        let env = ["CLAUDE_CONFIG_DIR": try XCTUnwrap(work.configDir)]
        let input = Data(#"{"model":{"display_name":"Opus"},"rate_limits":{"seven_day":{"used_percentage":7}}}"#.utf8)
        try write("printf 'main:%s:%s' \"${SWITCHCLO_BORROWED-no}\" \"${STATUSLINE_USAGE_LIMITS-unset}\"", to: paths.chainFile(key: ProfileKey.defaultKey))
        func output(_ environment: [String: String]) -> String {
            String(decoding: HookRunner(paths: paths, environment: environment).run(input: input).output, as: UTF8.self)
        }
        XCTAssertEqual(output(env), "Opus · 7d 7%\n")
        try PreferencesStore(paths: paths).save(Preferences(sharedEnvironment: true))
        XCTAssertEqual(output(env), "main:1:0")
        XCTAssertEqual(output([:]), "main:no:unset")
        try write("printf own", to: paths.chainFile(key: paths.key(of: work)))
        XCTAssertEqual(output(env), "own")
        XCTAssertEqual(UsageStore(paths: paths).read(key: paths.key(of: work))?.sevenDay?.usedPercentage, 7)
    }
}
