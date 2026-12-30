import AppKit
import Combine
import SwitchCLOCore
import SwiftUI

/// Borderless panel that can take clicks without bringing the app to the front.
private final class HoverPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// The menu bar item and the panel that opens when the pointer is over it.
@MainActor
final class StatusController: NSObject {
    private static let hideDelay: TimeInterval = 0.3
    private static let cornerRadius: CGFloat = 12
    private static let screenMargin: CGFloat = 8
    /// Slack around the item and the panel where the pointer still counts as inside.
    private static let hoverSlack: CGFloat = 3
    private static let iconSymbol = "person.2.fill"
    private static let autosaveName = "SwitchCLOStatusItem"
    /// Where AppKit keeps a status item's distance from the right edge of the menu bar.
    private static let positionKey = "NSStatusItem Preferred Position \(autosaveName)"
    /// First-launch distance from the right edge: close to the clock, so that menu bar
    /// managers, which hide what is left of their divider, leave the item visible.
    private static let initialPosition: Double = 260

    private let model: ProfilesModel
    private let statusItem: NSStatusItem
    private let panel: HoverPanel
    private let hosting: NSHostingView<PanelView>
    private var hideWork: DispatchWorkItem?
    private var mouseMonitors: [Any] = []
    private var pointerWasOver = false
    private var pinObserver: AnyCancellable?
    private var lastLabel: String?

    init(model: ProfilesModel) {
        self.model = model
        hosting = NSHostingView(rootView: PanelView(model: model, onQuit: { NSApp.terminate(nil) }))
        panel = HoverPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
        if UserDefaults.standard.object(forKey: Self.positionKey) == nil {
            UserDefaults.standard.set(Self.initialPosition, forKey: Self.positionKey)
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = Self.autosaveName
        super.init()
        configurePanel()
        configureButton()
        watchPointer()
        model.onLabelChange = { [weak self] percent in self?.updateLabel(percent: percent) }
        model.onRequestHide = { [weak self] in self?.dismissPanel() }
        pinObserver = model.$pinned.dropFirst().sink { [weak self] pinned in
            self?.pinChanged(pinned)
        }
        configureIcon()
        updateLabel(percent: nil)
    }

    private func configurePanel() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.blendingMode = .behindWindow
        background.wantsLayer = true
        background.layer?.cornerRadius = Self.cornerRadius
        background.layer?.masksToBounds = true

        hosting.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: background.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
        panel.contentView = background
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        button.target = self
        button.action = #selector(buttonClicked)
    }

    /// The system draws menu bar items outside the app, so tracking areas on the button never fire.
    /// Pointer moves are watched instead: the global monitor sees moves over other apps and the
    /// menu bar, the local one sees moves over our own panel.
    private func watchPointer() {
        let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            MainActor.assumeIsolated { self?.pointerMoved() }
            return event
        }
        mouseMonitors = [global, local].compactMap { $0 }
    }

    private func pointerMoved() {
        let over = pointerIsOverUs()
        guard over != pointerWasOver else { return }
        pointerWasOver = over
        hoverChanged(over)
    }

    private func configureIcon() {
        statusItem.button?.image = NSImage(systemSymbolName: Self.iconSymbol, accessibilityDescription: "SwitchCLO")
    }

    private func updateLabel(percent: Int?) {
        guard let button = statusItem.button else { return }
        let label = percent.map { "\($0)%" } ?? ""
        guard label != lastLabel else { return }
        button.title = label
        lastLabel = label
    }

    private func dismissPanel() {
        model.pinned = false
        hidePanel()
    }

    // MARK: - Showing and hiding

    @objc private func buttonClicked() {
        if panel.isVisible {
            model.pinned.toggle()
        } else {
            showPanel()
            model.pinned = true
        }
    }

    private func pinChanged(_ pinned: Bool) {
        if !pinned, !pointerIsOverUs() {
            hidePanel()
        }
    }

    private func hoverChanged(_ inside: Bool) {
        hideWork?.cancel()
        hideWork = nil
        if inside {
            showPanel()
            return
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.model.pinned, !self.pointerIsOverUs() else { return }
            self.hidePanel()
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hideDelay, execute: work)
    }

    private func pointerIsOverUs() -> Bool {
        let pointer = NSEvent.mouseLocation
        let slack = -Self.hoverSlack
        if panel.isVisible, panel.frame.insetBy(dx: slack, dy: slack).contains(pointer) { return true }
        if let frame = statusItem.button?.window?.frame, frame.insetBy(dx: slack, dy: slack).contains(pointer) {
            return true
        }
        return false
    }

    private func showPanel() {
        guard !panel.isVisible, let buttonFrame = statusItem.button?.window?.frame else { return }
        model.setPanelVisible(true)
        let size = hosting.fittingSize
        var x = buttonFrame.midX - size.width / 2
        if let screen = statusItem.button?.window?.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            x = min(max(x, visible.minX + Self.screenMargin), visible.maxX - size.width - Self.screenMargin)
        }
        let origin = NSPoint(x: x, y: buttonFrame.minY - size.height)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
    }

    private func hidePanel() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        model.setPanelVisible(false)
    }
}
