import AppKit
import Foundation
import os
import ServiceManagement
import SwitchCLOCore

struct ProfileCard: Identifiable, Equatable {
    let profile: Profile
    var account: AccountState
    var usage: PresentedUsage?
    var limitsEnabled: Bool
    var projects: [ProjectBinding] = []

    var id: UUID { profile.id }
}

@MainActor
final class ProfilesModel: ObservableObject {
    @Published private(set) var cards: [ProfileCard] = []
    @Published private(set) var now = Date()
    @Published private(set) var problem: String?
    @Published private(set) var launchAtLogin: Bool
    @Published var pinned = false
    @Published private(set) var sharedEnvironment = false

    /// Highest known percentage among all windows of the profiles, rounded; nil when nothing is known.
    var onLabelChange: ((_ highestPercent: Int?) -> Void)?
    var onRequestHide: (() -> Void)?

    private static let refreshInterval: TimeInterval = 5

    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "SwitchCLO", category: "profiles")
    private let paths: AppPaths
    private let store: ProfileStore
    private let usage: UsageStore
    private let installer: LimitsInstaller
    private let creator: ProfileCreator
    private let bindingStore: BindingStore
    private let preferences: PreferencesStore
    private let sharedMCP: SharedMCP
    private let memory: MemoryLinker
    private var bindings: [ProjectBinding] = []
    private var mcpSourceStamp: Date?
    private var profiles: [Profile] = []
    private var accounts: [UUID: AccountState] = [:]
    private var enabled: [UUID: Bool] = [:]
    private var watcher: DispatchSourceFileSystemObject?
    private var timer: Timer?

    init(paths: AppPaths = .live) {
        self.paths = paths
        store = ProfileStore(paths: paths)
        usage = UsageStore(paths: paths)
        installer = LimitsInstaller(paths: paths)
        creator = ProfileCreator(paths: paths)
        bindingStore = BindingStore(paths: paths)
        preferences = PreferencesStore(paths: paths)
        sharedMCP = SharedMCP(paths: paths)
        memory = MemoryLinker(paths: paths)
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func start() {
        installHook()
        load()
        watchUsage()
        timer = Timer.scheduledTimer(withTimeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshUsage() }
        }
    }

    /// Reads profiles, projects and usage from disk once.
    func load() {
        do {
            profiles = try store.load()
            bindings = try bindingStore.prune(keeping: profiles)
            sharedEnvironment = preferences.load().sharedEnvironment
            syncSharedMCP(force: true)
            try writeShellHelper()
        } catch {
            report("Could not load profiles", error)
        }
        reloadDetails()
    }

    /// A path with the home folder shortened to "~".
    func displayPath(_ path: String) -> String {
        let home = paths.home.path
        return path == home || path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    var homePath: String { paths.home.path }

    func setPanelVisible(_ visible: Bool) {
        if visible { reloadDetails() }
    }

    // MARK: - Reading

    private func installHook() {
        guard let bundled = Bundle.main.executableURL?.deletingLastPathComponent()
            .appendingPathComponent("switchclo-hook") else { return }
        do {
            try HookInstaller.install(bundled: bundled, paths: paths)
        } catch {
            report("Could not install the limits hook", error)
        }
    }

    private func reloadDetails() {
        for profile in profiles {
            accounts[profile.id] = AccountReader.read(paths.accountFile(of: profile))
            enabled[profile.id] = installer.isEnabled(profile)
        }
        refreshUsage()
    }

    private func refreshUsage() {
        now = Date()
        syncSharedMCP(force: false)
        cards = profiles.map { profile in
            ProfileCard(
                profile: profile,
                account: accounts[profile.id] ?? .fileMissing,
                usage: UsageSnapshot.combined(
                    live: usage.read(key: paths.key(of: profile)),
                    cached: UsageCacheReader.read(configDir: paths.configDir(of: profile))
                )?.presented(now: now),
                limitsEnabled: enabled[profile.id] ?? false,
                projects: bindings.filter { $0.profileID == profile.id }
            )
        }
        let known = cards.compactMap { $0.usage?.highestPercentage }
        onLabelChange?(known.max().map { Int($0.rounded()) })
    }

    private func watchUsage() {
        do {
            try FileManager.default.createDirectory(at: paths.usageDir, withIntermediateDirectories: true)
        } catch {
            report("Could not create the usage folder", error)
            return
        }
        let descriptor = open(paths.usageDir.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.refreshUsage() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        watcher = source
    }

    // MARK: - Actions

    /// `folder` is a bound project; without it the profile's own start folder is used.
    func openTerminal(_ profile: Profile, folder: String? = nil) {
        do {
            let start = folder ?? profile.workingDirectory ?? paths.home.path
            var arguments: [String] = []
            if sharedEnvironment, !profile.isDefault {
                syncSharedMCP(force: true)
                _ = try memory.link(profile: profile, workingDirectory: start)
                arguments = SharedLaunch(paths: paths).arguments()
            }
            let script = try Launcher.write(profile: profile, paths: paths, folder: start, arguments: arguments)
            NSWorkspace.shared.open(script, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
                guard let error else { return }
                Task { @MainActor in self?.report("Could not open the terminal", error) }
            }
            problem = nil
        } catch {
            report("Could not prepare the terminal", error)
        }
    }

    func chooseFolder(_ profile: Profile) {
        onRequestHide?()
        let start = profile.workingDirectory.map { URL(fileURLWithPath: $0) } ?? paths.home
        guard let folder = Dialogs.chooseFolder(message: "Folder where \(profile.name) starts Claude Code", start: start) else { return }
        perform("Could not save the folder") {
            profiles = try store.setWorkingDirectory(folder.path, for: profile.id)
        }
    }

    func bindProject(_ profile: Profile) {
        onRequestHide?()
        let message = "Project folder that always starts with \(profile.name)"
        guard let folder = Dialogs.chooseFolder(message: message, start: paths.home) else { return }
        perform("Could not save the project") {
            bindings = try bindingStore.bind(folder.path, to: profile.id)
            try writeShellHelper()
        }
    }

    func unbindProject(_ binding: ProjectBinding) {
        perform("Could not remove the project") {
            bindings = try bindingStore.unbind(binding.path)
            try writeShellHelper()
        }
    }

    func setSharedEnvironment(_ enabled: Bool) {
        onRequestHide?()
        if enabled {
            let message = "Other profiles will start with the settings, hooks and status line of Main (~/.claude/settings.json), with its MCP servers and with its memory folder for each project. Logins and sessions stay separate.\n\nSwitchCLO copies the MCP server list from ~/.claude.json into its own folder, readable only by you, and keeps it up to date. Server entries can hold API keys."
            guard Dialogs.confirm(title: "Share the Main environment?", message: message, button: "Share") else { return }
        }
        perform("Could not change the shared environment") {
            try preferences.save(Preferences(sharedEnvironment: enabled))
            sharedEnvironment = enabled
            if enabled {
                try sharedMCP.sync()
            } else {
                try sharedMCP.remove()
            }
            try writeShellHelper()
        }
    }

    func toggleLimits(_ profile: Profile) {
        onRequestHide?()
        let settings = paths.settingsFile(of: profile).path
        if installer.isEnabled(profile) {
            let message = "SwitchCLO edits \(settings) and saves a backup next to it. Your previous status line command comes back."
            guard Dialogs.confirm(title: "Disable limits for \(profile.name)?", message: message, button: "Disable") else { return }
            perform("Could not disable limits") { try installer.disable(profile) }
        } else {
            let message = "SwitchCLO edits \(settings) and saves a backup next to it. It sets the status line to its own small command. A status line you already have keeps working. Numbers appear after the next reply in a session of this profile."
            guard Dialogs.confirm(title: "Enable limits for \(profile.name)?", message: message, button: "Enable") else { return }
            perform("Could not enable limits") { try installer.enable(profile) }
        }
        reloadDetails()
    }

    func remove(_ profile: Profile) {
        onRequestHide?()
        let folder = paths.configDir(of: profile).path
        let message = "The profile leaves this list only. The folder \(folder) is not deleted, and its login and settings stay as they are. If limits are enabled there, they stay enabled until you disable them."
        guard Dialogs.confirm(title: "Remove \(profile.name) from the list?", message: message, button: "Remove", destructive: true) else { return }
        perform("Could not remove the profile") { try updateProfiles(try store.remove(id: profile.id)) }
    }

    func addProfile() {
        onRequestHide?()
        guard let request = Dialogs.newProfile(linkable: creator.linkableItems()) else { return }
        var created: Profile?
        perform("Could not add the profile") {
            let profile = try creator.create(name: request.name, links: request.links)
            created = profile
            try updateProfiles(try store.add(profile))
        }
        if let created { offerLogin(created) }
    }

    func addExistingDirectory() {
        onRequestHide?()
        guard let folder = Dialogs.chooseFolder(
            message: "Choose a Claude Code config folder", start: paths.home, canCreate: true
        ) else { return }
        guard let name = Dialogs.askName(title: "Name of this profile", suggestion: folder.lastPathComponent) else { return }
        perform("Could not add the folder") {
            let profile = try creator.existing(name: name, directory: folder)
            try updateProfiles(try store.add(profile))
        }
    }

    func copyShellHelper() {
        do {
            try writeShellHelper()
        } catch {
            report("Could not write the shell helper", error)
            return
        }
        let line = ShellHelper.sourceLine(paths: paths)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(line, forType: .string)
        onRequestHide?()
        Dialogs.inform(
            title: "Line copied",
            message: "Add this line to ~/.zshrc yourself. SwitchCLO never edits it.\n\n\(line)\n\nThen use: clo (the profile of the current folder) or clo <profile> [claude args]"
        )
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            problem = nil
        } catch {
            report("Could not change launch at login", error)
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: - Helpers

    private func offerLogin(_ profile: Profile) {
        let message = "A terminal opens with this profile. Run /login there to sign in."
        if Dialogs.confirm(title: "Log in to \(profile.name)?", message: message, button: "Open terminal") {
            openTerminal(profile)
        }
    }

    private func updateProfiles(_ updated: [Profile]) throws {
        profiles = updated
        bindings = try bindingStore.prune(keeping: updated)
        try writeShellHelper()
    }

    private func writeShellHelper() throws {
        let shared = sharedEnvironment ? SharedLaunch(paths: paths) : nil
        try ShellHelper.write(profiles: profiles, paths: paths, bindings: bindings, shared: shared)
    }

    /// Copies Main's MCP servers again when its account file changed.
    private func syncSharedMCP(force: Bool) {
        guard sharedEnvironment else { return }
        let source = paths.home.appendingPathComponent(".claude.json")
        let stamp = (try? source.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        guard force || stamp != mcpSourceStamp else { return }
        do {
            try sharedMCP.sync()
            mcpSourceStamp = stamp
        } catch {
            report("Could not update the shared MCP servers", error)
        }
    }

    private func perform(_ failure: String, _ work: () throws -> Void) {
        do {
            try work()
            problem = nil
        } catch {
            report(failure, error)
        }
        reloadDetails()
    }

    private func report(_ message: String, _ error: Error) {
        log.error("\(message, privacy: .public): \(String(describing: error), privacy: .public)")
        problem = "\(message): \(error.localizedDescription)"
    }
}
