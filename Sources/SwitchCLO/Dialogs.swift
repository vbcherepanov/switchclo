import AppKit
import SwitchCLOCore

struct NewProfileRequest {
    let name: String
    let links: [SharedItem]
}

/// Modal dialogs. The caller hides the hover panel first, because the panel floats above alerts.
@MainActor
enum Dialogs {
    private static let fieldWidth: CGFloat = 280

    static func confirm(title: String, message: String, button: String, destructive: Bool = false) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = destructive ? .warning : .informational
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func inform(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    static func newProfile(linkable: [SharedItem]) -> NewProfileRequest? {
        let alert = NSAlert()
        alert.messageText = "Add profile"
        alert.informativeText = "A new folder is created in ~/.claude-profiles. The profile has its own login and its own sessions."
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")

        let name = NSTextField(frame: NSRect(x: 0, y: 0, width: fieldWidth, height: 24))
        name.placeholderString = "Name, for example Work"
        var boxes: [(SharedItem, NSButton)] = []
        var views: [NSView] = [name]
        if !linkable.isEmpty {
            let caption = NSTextField(labelWithString: "Share from ~/.claude (symbolic links):")
            caption.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            views.append(caption)
            for item in linkable {
                let box = NSButton(checkboxWithTitle: item.rawValue, target: nil, action: nil)
                box.state = .on
                boxes.append((item, box))
                views.append(box)
            }
        }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.frame = NSRect(x: 0, y: 0, width: fieldWidth, height: stack.fittingSize.height)
        alert.accessoryView = stack
        alert.window.initialFirstResponder = name

        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let chosen = boxes.filter { $0.1.state == .on }.map(\.0)
        return NewProfileRequest(name: name.stringValue, links: chosen)
    }

    static func askName(title: String, suggestion: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: fieldWidth, height: 24))
        field.stringValue = suggestion
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }

    static func chooseFolder(message: String, start: URL?, canCreate: Bool = false) -> URL? {
        let panel = NSOpenPanel()
        panel.message = message
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = canCreate
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = start
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }
}
