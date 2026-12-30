import XCTest
@testable import SwitchCLOCore

final class InstallerTests: TempTestCase {
    private var installer: LimitsInstaller { LimitsInstaller(paths: paths) }

    private func backups(_ profile: Profile) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: paths.configDir(of: profile).path)
            .filter { $0.hasPrefix("settings.json.switchclo-bak-") }
    }

    func testEnableWithoutSettingsCreatesFile() throws {
        let profile = customProfile()
        try installer.enable(profile)
        XCTAssertTrue(installer.isEnabled(profile))
        let root = try readJSON(paths.settingsFile(of: profile))
        let line = try XCTUnwrap(root["statusLine"] as? [String: Any])
        XCTAssertEqual(line["type"] as? String, "command")
        XCTAssertEqual(line["command"] as? String, installer.hookCommand)
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.chainFile(key: paths.key(of: profile)).path))
        XCTAssertTrue(try backups(profile).isEmpty)
    }

    func testEnableKeepsUnknownKeysBacksUpAndChains() throws {
        let profile = customProfile()
        try write(#"{"model":"opus","env":{"A":"b/c"},"statusLine":{"type":"command","command":"~/old.sh","padding":2},"list":[1,2,{"x":null}]}"#, to: paths.settingsFile(of: profile))
        try installer.enable(profile, now: Date(timeIntervalSince1970: 1_700_000_000))
        let root = try readJSON(paths.settingsFile(of: profile))
        XCTAssertEqual(root["model"] as? String, "opus")
        XCTAssertEqual((root["env"] as? [String: String])?["A"], "b/c")
        XCTAssertEqual((root["list"] as? [Any])?.count, 3)
        let line = try XCTUnwrap(root["statusLine"] as? [String: Any])
        XCTAssertEqual(line["padding"] as? Int, 2)
        XCTAssertEqual(line["command"] as? String, installer.hookCommand)
        XCTAssertEqual(try String(contentsOf: paths.chainFile(key: paths.key(of: profile)), encoding: .utf8), "~/old.sh")
        let saved = try backups(profile)
        XCTAssertEqual(saved.count, 1)
        let original = try Data(contentsOf: paths.configDir(of: profile).appendingPathComponent(saved[0]))
        XCTAssertTrue(String(decoding: original, as: UTF8.self).contains("~/old.sh"))
    }

    func testEnableIsIdempotent() throws {
        let profile = customProfile()
        try write(#"{"statusLine":{"type":"command","command":"old"}}"#, to: paths.settingsFile(of: profile))
        try installer.enable(profile)
        let before = try Data(contentsOf: paths.settingsFile(of: profile))
        try installer.enable(profile)
        XCTAssertEqual(try Data(contentsOf: paths.settingsFile(of: profile)), before)
        XCTAssertEqual(try backups(profile).count, 1)
        XCTAssertEqual(try String(contentsOf: paths.chainFile(key: paths.key(of: profile)), encoding: .utf8), "old")
    }

    func testDisableRestoresPreviousCommand() throws {
        let profile = customProfile()
        try write(#"{"keep":true,"statusLine":{"type":"command","command":"old --flag 'x y'","padding":1}}"#, to: paths.settingsFile(of: profile))
        try installer.enable(profile)
        try installer.disable(profile)
        let root = try readJSON(paths.settingsFile(of: profile))
        XCTAssertEqual(root["keep"] as? Bool, true)
        let line = try XCTUnwrap(root["statusLine"] as? [String: Any])
        XCTAssertEqual(line["command"] as? String, "old --flag 'x y'")
        XCTAssertEqual(line["padding"] as? Int, 1)
        XCTAssertFalse(installer.isEnabled(profile))
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.chainFile(key: paths.key(of: profile)).path))
    }

    func testDisableWithoutPreviousRemovesStatusLine() throws {
        let profile = customProfile()
        try write(#"{"keep":1}"#, to: paths.settingsFile(of: profile))
        try installer.enable(profile)
        try installer.disable(profile)
        let root = try readJSON(paths.settingsFile(of: profile))
        XCTAssertNil(root["statusLine"])
        XCTAssertEqual(root["keep"] as? Int, 1)
        try installer.disable(profile)
        XCTAssertNil(try readJSON(paths.settingsFile(of: profile))["statusLine"])
    }

    func testDisableLeavesForeignStatusLineAlone() throws {
        let profile = customProfile()
        try write(#"{"statusLine":{"type":"command","command":"mine"}}"#, to: paths.settingsFile(of: profile))
        try installer.disable(profile)
        let line = try XCTUnwrap(try readJSON(paths.settingsFile(of: profile))["statusLine"] as? [String: Any])
        XCTAssertEqual(line["command"] as? String, "mine")
        XCTAssertTrue(try backups(profile).isEmpty)
    }

    func testBrokenSettingsAreNeverOverwritten() throws {
        let profile = customProfile()
        try write("{broken", to: paths.settingsFile(of: profile))
        XCTAssertThrowsError(try installer.enable(profile))
        XCTAssertEqual(try String(contentsOf: paths.settingsFile(of: profile), encoding: .utf8), "{broken")
        XCTAssertFalse(installer.isEnabled(profile))
    }

    func testEmptySettingsFileIsTreatedAsEmptyObject() throws {
        let profile = customProfile()
        try write("  \n", to: paths.settingsFile(of: profile))
        try installer.enable(profile)
        XCTAssertTrue(installer.isEnabled(profile))
    }

    func testPermissionsOfSettingsPreserved() throws {
        let profile = customProfile()
        try write("{}", to: paths.settingsFile(of: profile))
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.settingsFile(of: profile).path)
        try installer.enable(profile)
        let mode = try FileManager.default.attributesOfItem(atPath: paths.settingsFile(of: profile).path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
    }

    func testDefaultProfileUsesDefaultDirectory() throws {
        let main = Profile(name: "Main", configDir: nil)
        try installer.enable(main)
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.defaultConfigDir.appendingPathComponent("settings.json").path))
        XCTAssertTrue(installer.isEnabled(main))
    }

    func testHookCommandQuotesPathWithSpaces() {
        XCTAssertTrue(installer.hookCommand.hasPrefix("'"))
        XCTAssertTrue(installer.hookCommand.contains(paths.hookBinary.path))
    }

    func testHookInstallCopiesAndReplaces() throws {
        let bundled = root.appendingPathComponent("bundled-hook")
        try write("#!/bin/sh\necho one\n", to: bundled)
        try HookInstaller.install(bundled: bundled, paths: paths)
        XCTAssertEqual(try String(contentsOf: paths.hookBinary, encoding: .utf8), "#!/bin/sh\necho one\n")
        let mode = try FileManager.default.attributesOfItem(atPath: paths.hookBinary.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o755)
        try write("#!/bin/sh\necho two\n", to: bundled)
        try HookInstaller.install(bundled: bundled, paths: paths)
        XCTAssertEqual(try String(contentsOf: paths.hookBinary, encoding: .utf8), "#!/bin/sh\necho two\n")
        try HookInstaller.install(bundled: bundled, paths: paths)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: paths.binDir.path), ["switchclo-hook"])
    }
}
