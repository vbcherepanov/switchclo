import AppKit
import SwiftUI
import XCTest
@testable import SwitchCLO
@testable import SwitchCLOCore

/// Builds the panel from a made-up home folder. With SWITCHCLO_SNAPSHOT_DIR set it also saves
/// the picture used in the README, so the screenshot never shows a real account.
@MainActor
final class PanelSnapshotTests: XCTestCase {
    private var root: URL!
    private var paths: AppPaths!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("switchclo-panel-\(UUID().uuidString)", isDirectory: true)
        let home = root.appendingPathComponent("home", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        paths = AppPaths(home: home, support: root.appendingPathComponent("support", isDirectory: true))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func account(email: String, plan: String) -> String {
        #"{"oauthAccount":{"emailAddress":"\#(email)","planDisplayName":"\#(plan)"}}"#
    }

    private func seed() throws -> [Profile] {
        let now = Date()
        let work = Profile(name: "Work", configDir: paths.profilesRoot.appendingPathComponent("work").path)
        let main = Profile(name: "Main", configDir: nil, workingDirectory: paths.home.appendingPathComponent("code").path)
        try ProfileStore(paths: paths).save([main, work])
        try write(account(email: "alex@example.com", plan: "Ultra"), to: paths.accountFile(of: main))
        try write(account(email: "alex@company.example", plan: "Max"), to: paths.accountFile(of: work))

        let week = now.addingTimeInterval(3 * 86400 + 5 * 3600)
        let usage = UsageStore(paths: paths)
        try usage.write(UsageSnapshot(fiveHour: nil, sevenDay: UsageWindow(usedPercentage: 51, resetsAt: week), capturedAt: now), key: paths.key(of: main))
        try write(#"{"limits":[{"kind":"weekly_scoped","group":"weekly","percent":74,"resets_at":\#(Int(week.timeIntervalSince1970)),"scope_key":"fable"}]}"#, to: UsageCacheReader.file(configDir: paths.configDir(of: main)))
        try usage.write(UsageSnapshot(
            fiveHour: UsageWindow(usedPercentage: 92, resetsAt: now.addingTimeInterval(2 * 3600 + 14 * 60)),
            sevenDay: UsageWindow(usedPercentage: 38, resetsAt: now.addingTimeInterval(5 * 86400)),
            capturedAt: now.addingTimeInterval(-240)
        ), key: paths.key(of: work))

        let bindings = BindingStore(paths: paths)
        try bindings.bind(paths.home.appendingPathComponent("code/shop-api").path, to: work.id)
        try bindings.bind(paths.home.appendingPathComponent("code/billing").path, to: work.id)
        try PreferencesStore(paths: paths).save(Preferences(sharedEnvironment: true))
        return [main, work]
    }

    func testPanelShowsProfilesLimitsAndProjects() throws {
        let profiles = try seed()
        let model = ProfilesModel(paths: paths)
        model.load()

        XCTAssertNil(model.problem)
        XCTAssertTrue(model.sharedEnvironment)
        XCTAssertEqual(model.cards.map(\.profile.name), ["Main", "Work"])
        XCTAssertEqual(model.cards[0].usage?.windows.map(\.title), ["7 days", "7 days · Fable"])
        XCTAssertEqual(model.cards[1].usage?.windows.map(\.title), ["5 hours", "7 days"])
        XCTAssertEqual(model.cards[1].projects.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.sharedMCPFile.path))
        let helper = try String(contentsOf: paths.shellHelper, encoding: .utf8)
        XCTAssertTrue(helper.contains("_clo_shared \(ShellQuote.quote(try XCTUnwrap(profiles[1].configDir)))"))
        XCTAssertTrue(helper.contains("code/shop-api"))

        let image = try render(PanelView(model: model, onQuit: {}))
        XCTAssertGreaterThan(image.pixelsWide, 400)
        XCTAssertGreaterThan(image.pixelsHigh, 300)
        if let folder = ProcessInfo.processInfo.environment["SWITCHCLO_SNAPSHOT_DIR"], !folder.isEmpty {
            let data = try XCTUnwrap(image.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("panel.png"))
        }
    }

    private func render(_ view: PanelView) throws -> NSBitmapImageRep {
        _ = NSApplication.shared
        let appearance = try XCTUnwrap(NSAppearance(named: .darkAqua))
        let hosting = NSHostingView(rootView: view)
        let size = hosting.fittingSize
        let background = NSView(frame: NSRect(origin: .zero, size: size))
        background.wantsLayer = true
        background.layer?.backgroundColor = NSColor(calibratedWhite: 0.13, alpha: 1).cgColor
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true
        hosting.frame = background.bounds
        background.addSubview(hosting)
        let window = NSWindow(contentRect: background.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = appearance
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = background
        window.layoutIfNeeded()
        background.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let rep = try XCTUnwrap(background.bitmapImageRepForCachingDisplay(in: background.bounds))
        background.cacheDisplay(in: background.bounds, to: rep)
        return rep
    }
}
