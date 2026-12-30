import XCTest
@testable import SwitchCLOCore

final class UsageTests: TempTestCase {
    private let full = #"{"model":{"display_name":"Opus"},"rate_limits":{"five_hour":{"used_percentage":23.5,"resets_at":1738425600},"seven_day":{"used_percentage":41,"resets_at":1738857600}}}"#

    func testParseFull() throws {
        let input = try XCTUnwrap(StatusLineInput.parse(Data(full.utf8)))
        XCTAssertEqual(input.fiveHour, UsageWindow(usedPercentage: 23.5, resetsAt: Date(timeIntervalSince1970: 1738425600)))
        XCTAssertEqual(input.sevenDay?.usedPercentage, 41)
        XCTAssertEqual(input.modelName, "Opus")
        XCTAssertTrue(input.hasLimits)
    }

    func testParseOneWindowAndExtraSpendLimit() throws {
        let json = #"{"rate_limits":{"seven_day":{"used_percentage":5,"resets_at":10},"spend_limit":{"used_percentage":9}}}"#
        let input = try XCTUnwrap(StatusLineInput.parse(Data(json.utf8)))
        XCTAssertNil(input.fiveHour)
        XCTAssertEqual(input.sevenDay?.usedPercentage, 5)
    }

    func testParseWithoutRateLimitsAndGarbage() throws {
        let input = try XCTUnwrap(StatusLineInput.parse(Data(#"{"model":{"display_name":"Sonnet"}}"#.utf8)))
        XCTAssertFalse(input.hasLimits)
        XCTAssertEqual(input.modelName, "Sonnet")
        XCTAssertNil(StatusLineInput.parse(Data("not json".utf8)))
        XCTAssertNil(StatusLineInput.parse(Data()))
        XCTAssertNil(StatusLineInput.parse(Data("[1]".utf8)))
        let bad = try XCTUnwrap(StatusLineInput.parse(Data(#"{"rate_limits":{"five_hour":{"used_percentage":"x"},"seven_day":{"used_percentage":-3},"x":true}}"#.utf8)))
        XCTAssertFalse(bad.hasLimits)
        let bool = try XCTUnwrap(StatusLineInput.parse(Data(#"{"rate_limits":{"five_hour":{"used_percentage":true}}}"#.utf8)))
        XCTAssertFalse(bool.hasLimits)
    }

    func testResetsAtMayBeAbsent() throws {
        let input = try XCTUnwrap(StatusLineInput.parse(Data(#"{"rate_limits":{"five_hour":{"used_percentage":10}}}"#.utf8)))
        XCTAssertEqual(input.fiveHour, UsageWindow(usedPercentage: 10, resetsAt: nil))
    }

    func testMergeKeepsLastKnownWindow() throws {
        let t1 = Date(timeIntervalSince1970: 1000)
        let t2 = Date(timeIntervalSince1970: 2000)
        let store = UsageStore(paths: paths)
        let first = StatusLineInput(fiveHour: UsageWindow(usedPercentage: 10, resetsAt: nil), sevenDay: UsageWindow(usedPercentage: 20, resetsAt: nil))
        try store.update(key: "k", with: first, at: t1)
        let second = StatusLineInput(fiveHour: UsageWindow(usedPercentage: 30, resetsAt: nil))
        let merged = try store.update(key: "k", with: second, at: t2)
        XCTAssertEqual(merged.fiveHour?.usedPercentage, 30)
        XCTAssertEqual(merged.sevenDay?.usedPercentage, 20)
        XCTAssertEqual(merged.capturedAt, t2)
        XCTAssertEqual(store.read(key: "k"), merged)
    }

    func testReadMissingOrCorruptIsNil() throws {
        let store = UsageStore(paths: paths)
        XCTAssertNil(store.read(key: "none"))
        try write("garbage", to: paths.usageFile(key: "bad"))
        XCTAssertNil(store.read(key: "bad"))
    }

    func testResetInThePast() {
        let now = Date(timeIntervalSince1970: 5000)
        let snapshot = UsageSnapshot(
            fiveHour: UsageWindow(usedPercentage: 80, resetsAt: Date(timeIntervalSince1970: 4000)),
            sevenDay: UsageWindow(usedPercentage: 150, resetsAt: Date(timeIntervalSince1970: 9000)),
            capturedAt: Date(timeIntervalSince1970: 3000)
        )
        let shown = snapshot.presented(now: now)
        XCTAssertEqual(shown.fiveHour, PresentedWindow(percentage: 0, resetsAt: nil, hasReset: true))
        XCTAssertEqual(shown.sevenDay?.percentage, 100)
        XCTAssertEqual(shown.sevenDay?.hasReset, false)
    }

    func testUltraReportsOnlySevenDay() throws {
        let json = #"{"rate_limits":{"seven_day":{"used_percentage":51,"resets_at":9000}}}"#
        let input = try XCTUnwrap(StatusLineInput.parse(Data(json.utf8)))
        let shown = UsageSnapshot.from(input, at: Date(timeIntervalSince1970: 100)).presented(now: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(shown.windows.map(\.key), ["seven_day"])
        XCTAssertNil(shown.fiveHour)
        XCTAssertEqual(shown.highestPercentage, 51)
        XCTAssertFalse(shown.hasReset)
    }

    func testUnknownWindowsAreKeptAndOrdered() throws {
        let json = #"{"rate_limits":{"seven_day_fable":{"used_percentage":70,"resets_at":9000},"zeta":{"used_percentage":1},"seven_day":{"used_percentage":20},"five_hour":{"used_percentage":5},"note":"text","flag":true}}"#
        let input = try XCTUnwrap(StatusLineInput.parse(Data(json.utf8)))
        XCTAssertEqual(input.extra.keys.sorted(), ["seven_day_fable", "zeta"])
        XCTAssertEqual(input.reportedKeys, ["five_hour", "flag", "note", "seven_day", "seven_day_fable", "zeta"])
        let shown = UsageSnapshot.from(input, at: Date(timeIntervalSince1970: 100)).presented(now: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(shown.windows.map(\.key), ["five_hour", "seven_day", "seven_day_fable", "zeta"])
        XCTAssertEqual(shown.windows.map(\.title), ["5 hours", "7 days", "7 days · Fable", "Zeta"])
        XCTAssertEqual(shown.windows.map(\.shortTitle), ["5h", "7d", "7d Fable", "Zeta"])
        XCTAssertEqual(shown.highestPercentage, 70)
        XCTAssertEqual(shown.window("seven_day_fable")?.percentage, 70)
    }

    func testWindowTitles() {
        XCTAssertEqual(WindowTitle.long("five_hour_opus_4"), "5 hours · Opus 4")
        XCTAssertEqual(WindowTitle.long("spend_limit"), "Spend limit")
        XCTAssertEqual(WindowTitle.short("seven_day"), "7d")
        XCTAssertEqual(WindowTitle.long("seven_days"), "Seven days")
    }

    func testMergeKeepsExtraWindowsAndKeys() throws {
        let store = UsageStore(paths: paths)
        let fable = UsageWindow(usedPercentage: 40, resetsAt: nil)
        let first = StatusLineInput(sevenDay: UsageWindow(usedPercentage: 20, resetsAt: nil), extra: ["seven_day_fable": fable], reportedKeys: ["seven_day", "seven_day_fable"])
        try store.update(key: "k", with: first, at: Date(timeIntervalSince1970: 1000))
        let merged = try store.update(key: "k", with: StatusLineInput(extra: ["other": fable]), at: Date(timeIntervalSince1970: 2000))
        XCTAssertEqual(merged.extra.keys.sorted(), ["other", "seven_day_fable"])
        XCTAssertEqual(merged.reportedKeys, ["seven_day", "seven_day_fable"])
        XCTAssertEqual(store.read(key: "k"), merged)
    }

    func testReadsFileOfVersion100() throws {
        try write(#"{"capturedAt":1798617116.879014,"sevenDay":{"resetsAt":1798689600,"usedPercentage":51}}"#, to: paths.usageFile(key: "old"))
        let snapshot = try XCTUnwrap(UsageStore(paths: paths).read(key: "old"))
        XCTAssertEqual(snapshot.sevenDay?.usedPercentage, 51)
        XCTAssertNil(snapshot.fiveHour)
        XCTAssertTrue(snapshot.extra.isEmpty)
        XCTAssertTrue(snapshot.reportedKeys.isEmpty)
    }

    func testSnapshotWithoutWindowsPresentsNone() {
        let shown = UsageSnapshot(fiveHour: nil, sevenDay: nil, capturedAt: Date(timeIntervalSince1970: 1)).presented(now: Date(timeIntervalSince1970: 2))
        XCTAssertTrue(shown.windows.isEmpty)
        XCTAssertNil(shown.highestPercentage)
    }

    func testCachedFableLimitIsAddedToLive() throws {
        let json = #"{"five_hour":null,"limits":[{"kind":"weekly_all","group":"weekly","percent":51,"resets_at":"2026-12-31T04:00:00+00:00","percent_precise":51.0},{"kind":"weekly_scoped","group":"weekly","percent":70,"resets_at":"2026-12-31T04:00:00.500Z","scope":{"model":{"id":null,"display_name":"Fable"}},"percent_precise":69.3,"scope_key":"fable"},{"kind":"odd","percent":"x"},"junk"]}"#
        let windows = UsageCacheReader.parse(Data(json.utf8))
        XCTAssertEqual(windows.keys.sorted(), ["seven_day", "seven_day_fable"])
        XCTAssertEqual(windows["seven_day_fable"]?.usedPercentage, 69.3)
        XCTAssertEqual(windows["seven_day"]?.resetsAt, Date(timeIntervalSince1970: 1798689600))
        XCTAssertEqual(windows["seven_day_fable"]?.resetsAt, Date(timeIntervalSince1970: 1798689600.5))

        let cached = CachedLimits(windows: windows, fetchedAt: Date(timeIntervalSince1970: 50))
        let live = UsageSnapshot(fiveHour: nil, sevenDay: UsageWindow(usedPercentage: 55, resetsAt: nil), capturedAt: Date(timeIntervalSince1970: 100))
        let shown = try XCTUnwrap(UsageSnapshot.combined(live: live, cached: cached)).presented(now: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(shown.windows.map(\.title), ["7 days", "7 days · Fable"])
        XCTAssertEqual(shown.sevenDay?.percentage, 55)
        XCTAssertEqual(shown.highestPercentage, 69.3)
        XCTAssertEqual(shown.capturedAt, Date(timeIntervalSince1970: 100))
    }

    func testCachedLimitsAloneAndScopeNames() throws {
        let json = #"{"limits":[{"kind":"session","group":"session","percent":12},{"kind":"weekly_scoped","group":"weekly","percent":3,"scope":{"model":{"display_name":"Opus 5"}}},{"kind":"daily_thing","percent":4}]}"#
        let windows = UsageCacheReader.parse(Data(json.utf8))
        XCTAssertEqual(windows.keys.sorted(), ["daily_thing", "five_hour", "seven_day_opus_5"])
        let cached = CachedLimits(windows: windows, fetchedAt: Date(timeIntervalSince1970: 50))
        let shown = try XCTUnwrap(UsageSnapshot.combined(live: nil, cached: cached)).presented(now: Date(timeIntervalSince1970: 60))
        XCTAssertEqual(shown.windows.map(\.title), ["5 hours", "Daily thing", "7 days · Opus 5"])
        XCTAssertEqual(shown.capturedAt, Date(timeIntervalSince1970: 50))
        XCTAssertNil(UsageSnapshot.combined(live: nil, cached: nil))
    }

    func testUsageCacheFile() throws {
        let dir = paths.home.appendingPathComponent("profile", isDirectory: true)
        XCTAssertNil(UsageCacheReader.read(configDir: dir))
        try write("garbage", to: UsageCacheReader.file(configDir: dir))
        XCTAssertNil(UsageCacheReader.read(configDir: dir))
        try write(#"{"limits":[]}"#, to: UsageCacheReader.file(configDir: dir))
        XCTAssertNil(UsageCacheReader.read(configDir: dir))
        try write(#"{"limits":[{"kind":"weekly_scoped","group":"weekly","percent":70,"scope_key":"fable"}]}"#, to: UsageCacheReader.file(configDir: dir))
        XCTAssertEqual(UsageCacheReader.read(configDir: dir)?.windows, ["seven_day_fable": UsageWindow(usedPercentage: 70, resetsAt: nil)])
    }

    func testFormatting() {
        let now = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(Formatting.resetsIn(Date(timeIntervalSince1970: 2 * 3600 + 14 * 60 + 5), now: now), "2h 14m")
        XCTAssertEqual(Formatting.resetsIn(Date(timeIntervalSince1970: 45 * 60), now: now), "45m")
        XCTAssertEqual(Formatting.resetsIn(Date(timeIntervalSince1970: 3 * 86400 + 4 * 3600), now: now), "3d 4h")
        XCTAssertEqual(Formatting.resetsIn(Date(timeIntervalSince1970: 20), now: now), "less than a minute")
        let later = Date(timeIntervalSince1970: 100000)
        XCTAssertEqual(Formatting.updatedAgo(later.addingTimeInterval(-10), now: later), "just now")
        XCTAssertEqual(Formatting.updatedAgo(later.addingTimeInterval(-300), now: later), "5 min ago")
        XCTAssertEqual(Formatting.updatedAgo(later.addingTimeInterval(-7300), now: later), "2 h ago")
        XCTAssertEqual(Formatting.updatedAgo(later.addingTimeInterval(-200000), now: later), "2 d ago")
        XCTAssertEqual(Formatting.percent(23.5), "24%")
    }
}
