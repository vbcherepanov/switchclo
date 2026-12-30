import XCTest
@testable import SwitchCLOCore

final class ProfileTests: TempTestCase {
    func testFirstLaunchCreatesMain() throws {
        let profiles = try ProfileStore(paths: paths).load()
        XCTAssertEqual(profiles.count, 1)
        XCTAssertEqual(profiles[0].name, "Main")
        XCTAssertNil(profiles[0].configDir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.profilesFile.path))
    }

    func testRoundTrip() throws {
        let store = ProfileStore(paths: paths)
        _ = try store.load()
        let work = customProfile()
        try store.add(work)
        try store.setWorkingDirectory("/tmp/x y", for: work.id)
        let loaded = try ProfileStore(paths: paths).load()
        XCTAssertEqual(loaded.map(\.name), ["Main", "Work"])
        XCTAssertEqual(loaded[1].workingDirectory, "/tmp/x y")
        XCTAssertEqual(loaded[1].id, work.id)
    }

    func testDuplicateNameAndDirectoryRejected() throws {
        let store = ProfileStore(paths: paths)
        _ = try store.load()
        let work = customProfile()
        try store.add(work)
        XCTAssertThrowsError(try store.add(Profile(name: "work", configDir: "/tmp/other"))) {
            XCTAssertEqual($0 as? ProfileError, .duplicateName("work"))
        }
        XCTAssertThrowsError(try store.add(Profile(name: "Again", configDir: work.configDir))) {
            XCTAssertEqual($0 as? ProfileError, .duplicateDirectory(work.configDir!))
        }
        XCTAssertThrowsError(try store.add(Profile(name: "Dup default", configDir: paths.defaultConfigDir.path)))
        XCTAssertThrowsError(try store.add(Profile(name: "  ", configDir: "/tmp/q"))) {
            XCTAssertEqual($0 as? ProfileError, .emptyName)
        }
    }

    func testRemoveKeepsDirectoryAndRefusesMain() throws {
        let store = ProfileStore(paths: paths)
        let main = try store.load()[0]
        let work = customProfile()
        let created = try ProfileCreator(paths: paths).create(name: "Work", links: [])
        try store.add(created)
        XCTAssertThrowsError(try store.remove(id: main.id)) {
            XCTAssertEqual($0 as? ProfileError, .cannotRemoveDefault)
        }
        let left = try store.remove(id: created.id)
        XCTAssertEqual(left.map(\.name), ["Main"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: created.configDir!))
        XCTAssertThrowsError(try store.remove(id: work.id))
    }

    func testBrokenStoreIsReportedNotOverwritten() throws {
        try write("{not json", to: paths.profilesFile)
        XCTAssertThrowsError(try ProfileStore(paths: paths).load())
        XCTAssertEqual(try String(contentsOf: paths.profilesFile, encoding: .utf8), "{not json")
    }

    func testKeyDerivation() {
        let home = paths.home
        XCTAssertEqual(ProfileKey.key(configDir: nil, home: home), "default")
        XCTAssertEqual(ProfileKey.key(configDir: "", home: home), "default")
        XCTAssertEqual(ProfileKey.key(configDir: home.appendingPathComponent(".claude").path, home: home), "default")
        let key = ProfileKey.key(configDir: "/tmp/a", home: home)
        XCTAssertEqual(key.count, 16)
        XCTAssertTrue(key.allSatisfy { $0.isHexDigit })
        XCTAssertEqual(key, ProfileKey.key(configDir: "/tmp/a/", home: home))
        XCTAssertEqual(key, ProfileKey.key(configDir: "/tmp/b/../a", home: home))
        XCTAssertNotEqual(key, ProfileKey.key(configDir: "/tmp/b", home: home))
    }

    func testSlug() {
        XCTAssertEqual(Slug.make("Work Account #2"), "work-account-2")
        XCTAssertEqual(Slug.make("  Café  Ünï "), "cafe-uni")
        XCTAssertEqual(Slug.make("Рабочий"), "profile")
        XCTAssertEqual(Slug.make("--a--b--"), "a-b")
        XCTAssertEqual(Slug.unique("work", taken: ["work", "work-2"]), "work-3")
        XCTAssertEqual(Slug.unique("work", taken: []), "work")
    }

    func testCreatorUniqueDirectoriesPermissionsAndLinks() throws {
        try write("rules", to: paths.defaultConfigDir.appendingPathComponent("CLAUDE.md"))
        try FileManager.default.createDirectory(at: paths.defaultConfigDir.appendingPathComponent("skills"), withIntermediateDirectories: true)
        let creator = ProfileCreator(paths: paths)
        XCTAssertEqual(Set(creator.linkableItems()), [.claudeMd, .skills])

        let first = try creator.create(name: "Work", links: [.claudeMd, .skills, .agents])
        let second = try creator.create(name: "work", links: [])
        XCTAssertEqual(URL(fileURLWithPath: first.configDir!).lastPathComponent, "work")
        XCTAssertEqual(URL(fileURLWithPath: second.configDir!).lastPathComponent, "work-2")
        let mode = try FileManager.default.attributesOfItem(atPath: first.configDir!)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o700)
        let link = try FileManager.default.destinationOfSymbolicLink(atPath: first.configDir! + "/CLAUDE.md")
        XCTAssertEqual(link, paths.defaultConfigDir.appendingPathComponent("CLAUDE.md").path)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.configDir! + "/agents"))
        XCTAssertThrowsError(try creator.create(name: " ", links: []))
    }

    func testExistingDirectoryMustBeAFolder() throws {
        let creator = ProfileCreator(paths: paths)
        let file = root.appendingPathComponent("file.txt")
        try write("x", to: file)
        XCTAssertThrowsError(try creator.existing(name: "F", directory: file))
        let dir = root.appendingPathComponent("dir")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let profile = try creator.existing(name: "D", directory: dir)
        XCTAssertEqual(profile.configDir, dir.standardizedFileURL.path)
    }
}
