import XCTest
@testable import SwitchCLOCore

final class HookTests: TempTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func runner(env: [String: String] = [:]) -> HookRunner {
        HookRunner(paths: paths, environment: env, now: { self.now })
    }

    private func json(five: Double?, seven: Double?, model: String = "Opus") -> Data {
        var limits: [String] = []
        let reset = Int(now.timeIntervalSince1970) + 3600
        if let five { limits.append(#""five_hour":{"used_percentage":\#(five),"resets_at":\#(reset)}"#) }
        if let seven { limits.append(#""seven_day":{"used_percentage":\#(seven),"resets_at":\#(reset)}"#) }
        let rate = limits.isEmpty ? "" : #","rate_limits":{\#(limits.joined(separator: ","))}"#
        return Data(#"{"model":{"display_name":"\#(model)"}\#(rate)}"#.utf8)
    }

    func testWritesSnapshotAndPrintsDefaultLine() throws {
        let result = runner().run(input: json(five: 23.5, seven: 41))
        XCTAssertEqual(String(decoding: result.output, as: UTF8.self), "Opus · 5h 24% · 7d 41%\n")
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertNil(result.warning)
        let snapshot = try XCTUnwrap(UsageStore(paths: paths).read(key: "default"))
        XCTAssertEqual(snapshot.fiveHour?.usedPercentage, 23.5)
        XCTAssertEqual(snapshot.capturedAt, now)
    }

    func testKeyFromConfigDirEnvironment() throws {
        let dir = "/tmp/switchclo-profile-x"
        _ = runner(env: ["CLAUDE_CONFIG_DIR": dir]).run(input: json(five: 5, seven: nil))
        let key = ProfileKey.key(configDir: dir, home: paths.home)
        XCTAssertNotNil(UsageStore(paths: paths).read(key: key))
        XCTAssertNil(UsageStore(paths: paths).read(key: "default"))
        _ = runner(env: ["CLAUDE_CONFIG_DIR": ""]).run(input: json(five: 6, seven: nil))
        XCTAssertEqual(UsageStore(paths: paths).read(key: "default")?.fiveHour?.usedPercentage, 6)
    }

    func testMissingWindowKeepsLastKnown() throws {
        _ = runner().run(input: json(five: 10, seven: 20))
        let result = runner().run(input: json(five: 30, seven: nil))
        XCTAssertEqual(String(decoding: result.output, as: UTF8.self), "Opus · 5h 30% · 7d 20%\n")
        let noLimits = runner().run(input: json(five: nil, seven: nil, model: "Sonnet"))
        XCTAssertEqual(String(decoding: noLimits.output, as: UTF8.self), "Sonnet · 5h 30% · 7d 20%\n")
        XCTAssertEqual(UsageStore(paths: paths).read(key: "default")?.fiveHour?.usedPercentage, 30)
    }

    func testGarbageInputStillPrintsAndNeverFails() {
        let result = runner().run(input: Data("garbage".utf8))
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(String(decoding: result.output, as: UTF8.self), "\n")
        XCTAssertNil(UsageStore(paths: paths).read(key: "default"))
    }

    func testChainReceivesStdinAndPassesThroughOutputAndExitCode() throws {
        try write("cat; echo; exit 7", to: paths.chainFile(key: "default"))
        let input = json(five: 12, seven: nil)
        let result = runner().run(input: input)
        XCTAssertEqual(result.exitCode, 7)
        XCTAssertEqual(result.output, input + Data("\n".utf8))
        XCTAssertEqual(UsageStore(paths: paths).read(key: "default")?.fiveHour?.usedPercentage, 12)
    }

    func testChainRunsEvenWhenSnapshotCannotBeWritten() throws {
        try write("x", to: paths.usageDir)
        try write("echo chained", to: paths.chainFile(key: "default"))
        let result = runner().run(input: json(five: 1, seven: 2))
        XCTAssertEqual(String(decoding: result.output, as: UTF8.self), "chained\n")
        XCTAssertNotNil(result.warning)
    }

    func testChainThatIgnoresLargeStdin() throws {
        try write("echo done", to: paths.chainFile(key: "default"))
        var big = Data(#"{"pad":""#.utf8)
        big.append(Data(repeating: 0x61, count: 2_000_000))
        big.append(Data(#""}"#.utf8))
        let result = runner().run(input: big)
        XCTAssertEqual(String(decoding: result.output, as: UTF8.self), "done\n")
    }

    func testEmptyChainFileIsIgnored() throws {
        try write("  \n", to: paths.chainFile(key: "default"))
        let result = runner().run(input: json(five: 1, seven: nil))
        XCTAssertEqual(String(decoding: result.output, as: UTF8.self), "Opus · 5h 1%\n")
    }

    func testExpiredWindowShownAsZeroInDefaultLine() throws {
        _ = runner().run(input: json(five: 90, seven: 50))
        let later = HookRunner(paths: paths, environment: [:], now: { self.now.addingTimeInterval(7200) })
        let result = later.run(input: json(five: nil, seven: nil))
        XCTAssertEqual(String(decoding: result.output, as: UTF8.self), "Opus · 5h 0% · 7d 0%\n")
    }
}
