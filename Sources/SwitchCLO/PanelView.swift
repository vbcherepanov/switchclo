import AppKit
import SwitchCLOCore
import SwiftUI

private enum Layout {
    static let width: CGFloat = 400
    static let padding: CGFloat = 12
    static let sectionSpacing: CGFloat = 10
    static let cardPadding: CGFloat = 14
    static let cardRadius: CGFloat = 14
    static let cardSpacing: CGFloat = 12
    static let barHeight: CGFloat = 6
    static let avatarSize: CGFloat = 34
    static let warnAt = 70.0
    static let dangerAt = 90.0
}

private enum Tint {
    static let calm = Color(red: 0.20, green: 0.78, blue: 0.55)
    static let warn = Color(red: 1.00, green: 0.66, blue: 0.20)
    static let danger = Color(red: 1.00, green: 0.33, blue: 0.36)
    static let brand = Color(red: 0.85, green: 0.47, blue: 0.34)

    static func usage(_ percentage: Double) -> Color {
        if percentage >= Layout.dangerAt { return danger }
        if percentage >= Layout.warnAt { return warn }
        return calm
    }
}

struct PanelView: View {
    @ObservedObject var model: ProfilesModel
    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            ForEach(model.cards) { card in
                CardView(card: card, now: model.now, model: model)
            }
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Tint.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            footer
        }
        .padding(Layout.padding)
        .frame(width: Layout.width)
    }

    private var footer: some View {
        HStack(spacing: 4) {
            Menu {
                Button("New profile") { model.addProfile() }
                Button("Existing folder") { model.addExistingDirectory() }
            } label: {
                Label("Add", systemImage: "plus")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Menu {
                Toggle("Share Main settings, MCP and memory", isOn: Binding(
                    get: { model.sharedEnvironment },
                    set: { model.setSharedEnvironment($0) }
                ))
                Toggle("Launch at login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                Divider()
                Button("Copy shell helper line") { model.copyShellHelper() }
            } label: {
                Label("Settings", systemImage: "gearshape")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Spacer()
            if model.sharedEnvironment {
                Label("shared", systemImage: "link")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .help("Other profiles use the settings, MCP servers and memory of Main")
            }
            FooterButton(
                title: model.pinned ? "Unpin window" : "Pin window",
                symbol: model.pinned ? "pin.fill" : "pin",
                iconOnly: true
            ) { model.pinned.toggle() }
            FooterButton(title: "Quit", symbol: "power", iconOnly: true, action: onQuit)
        }
        .font(.callout)
        .padding(.horizontal, 4)
    }
}

private struct FooterButton: View {
    let title: String
    let symbol: String
    var iconOnly = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if iconOnly {
                Image(systemName: symbol).frame(width: 22, height: 22)
            } else {
                Label(title, systemImage: symbol)
            }
        }
        .buttonStyle(.borderless)
        .help(title)
    }
}

private struct CardView: View {
    let card: ProfileCard
    let now: Date
    let model: ProfilesModel

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.cardSpacing) {
            header
            if let windows = card.usage?.windows, !windows.isEmpty {
                VStack(spacing: 10) {
                    ForEach(windows) { entry in
                        WindowRow(title: entry.title, window: entry.window, now: now)
                    }
                }
            }
            if !card.projects.isEmpty {
                VStack(spacing: 4) {
                    ForEach(card.projects) { binding in
                        ProjectRow(binding: binding, profile: card.profile, model: model)
                    }
                }
            }
            HStack(spacing: 6) {
                Image(systemName: "folder")
                Text(folderText).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Text(updateText).lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.tertiary)
            buttons
        }
        .padding(Layout.cardPadding)
        .background(
            RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08))
        )
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(Tint.brand.gradient)
                Text(card.profile.name.prefix(1).uppercased())
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .frame(width: Layout.avatarSize, height: Layout.avatarSize)
            VStack(alignment: .leading, spacing: 1) {
                Text(card.profile.name).font(.system(size: 14, weight: .semibold))
                Text(accountText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if let plan = planName {
                Text(plan)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(Tint.brand)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Tint.brand.opacity(0.16)))
            }
        }
    }

    private var planName: String? {
        if case .loggedIn(let info) = card.account { return info.planName }
        return nil
    }

    private var accountText: String {
        switch card.account {
        case .loggedIn(let info):
            return info.email
        case .notLoggedIn, .fileMissing:
            return "not logged in"
        case .unreadable:
            return "account file is unreadable"
        }
    }

    private var updateText: String {
        guard let usage = card.usage else { return "no data yet: open a session" }
        guard !usage.windows.isEmpty else { return "this plan reports no limits" }
        return "updated \(Formatting.updatedAgo(usage.capturedAt, now: now))"
    }

    private var folderText: String {
        model.displayPath(card.profile.workingDirectory ?? model.homePath)
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            Button { model.openTerminal(card.profile) } label: {
                Label("Open terminal", systemImage: "terminal.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(Tint.brand)
            Button { model.chooseFolder(card.profile) } label: {
                Label("Folder", systemImage: "folder")
            }
            Spacer()
            Menu {
                Button("Bind project folder…") { model.bindProject(card.profile) }
                Button(card.limitsEnabled ? "Disable limits" : "Enable limits") { model.toggleLimits(card.profile) }
                if !card.profile.isDefault {
                    Divider()
                    Button("Remove profile", role: .destructive) { model.remove(card.profile) }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More")
        }
        .controlSize(.regular)
    }
}

private struct ProjectRow: View {
    let binding: ProjectBinding
    let profile: Profile
    let model: ProfilesModel

    var body: some View {
        HStack(spacing: 6) {
            Button { model.openTerminal(profile, folder: binding.path) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "shippingbox.fill").foregroundStyle(Tint.brand)
                    Text(name).font(.system(size: 12, weight: .medium))
                    Text(parent)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.head)
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open a terminal in \(binding.path)")
            Button { model.unbindProject(binding) } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .help("Unbind this folder")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    private var name: String { URL(fileURLWithPath: binding.path).lastPathComponent }

    private var parent: String {
        model.displayPath(URL(fileURLWithPath: binding.path).deletingLastPathComponent().path)
    }
}

private struct WindowRow: View {
    let title: String
    let window: PresentedWindow
    let now: Date

    var body: some View {
        VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title).font(.system(size: 12, weight: .medium))
                Text(resetText)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(Formatting.percent(window.percentage))
                    .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Tint.usage(window.percentage))
            }
            UsageBar(fraction: window.percentage / 100, color: Tint.usage(window.percentage))
        }
    }

    private var resetText: String {
        if window.hasReset { return "has reset" }
        guard let end = window.resetsAt else { return "" }
        return "resets in \(Formatting.resetsIn(end, now: now))"
    }
}

private struct UsageBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10))
                Capsule()
                    .fill(LinearGradient(colors: [color.opacity(0.65), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(Layout.barHeight, proxy.size.width * max(0, min(1, fraction))))
                    .opacity(fraction > 0 ? 1 : 0)
            }
        }
        .frame(height: Layout.barHeight)
    }
}
