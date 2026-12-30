import XCTest
@testable import SwitchCLOCore

final class AccountTests: TempTestCase {
    func testLoggedIn() throws {
        let file = root.appendingPathComponent("a.json")
        try write(#"{"oauthAccount":{"emailAddress":"a@b.c","displayName":"Ann","organizationName":"Org","planDisplayName":"Max 20x"},"x":1}"#, to: file)
        XCTAssertEqual(AccountReader.read(file), .loggedIn(AccountInfo(email: "a@b.c", displayName: "Ann", planName: "Max 20x", organizationName: "Org")))
    }

    func testPlanAbsent() throws {
        let file = root.appendingPathComponent("a.json")
        try write(#"{"oauthAccount":{"emailAddress":"a@b.c"}}"#, to: file)
        XCTAssertEqual(AccountReader.read(file), .loggedIn(AccountInfo(email: "a@b.c", displayName: nil, planName: nil, organizationName: nil)))
    }

    func testNotLoggedIn() throws {
        let file = root.appendingPathComponent("a.json")
        try write(#"{"numStartups":3}"#, to: file)
        XCTAssertEqual(AccountReader.read(file), .notLoggedIn)
        try write(#"{"oauthAccount":{"displayName":"x"}}"#, to: file)
        XCTAssertEqual(AccountReader.read(file), .notLoggedIn)
    }

    func testMissingAndBroken() throws {
        let file = root.appendingPathComponent("a.json")
        XCTAssertEqual(AccountReader.read(file), .fileMissing)
        try write("{oops", to: file)
        XCTAssertEqual(AccountReader.read(file), .unreadable)
        try write("[1,2]", to: file)
        XCTAssertEqual(AccountReader.read(file), .unreadable)
    }

    func testAccountFileLocation() {
        XCTAssertEqual(paths.accountFile(of: Profile(name: "Main", configDir: nil)).path, paths.home.path + "/.claude.json")
        XCTAssertEqual(paths.accountFile(of: Profile(name: "W", configDir: "/x/y")).path, "/x/y/.claude.json")
    }
}
