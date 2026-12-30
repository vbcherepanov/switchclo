import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = ProfilesModel()
    private var status: StatusController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        status = StatusController(model: model)
        model.start()
    }
}

@main
enum SwitchCLOApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
