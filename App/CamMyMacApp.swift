import SwiftUI

@main
struct CamMyMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private lazy var model = CameraModel()
    private let popover = NSPopover()
    private lazy var item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var uninstaller: Uninstaller?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.dropFirst().first == "--purge" {
            uninstaller = Uninstaller()
            uninstaller?.start()
            return
        }
        model.start()
        item.button?.image = NSImage(named: "MenuBar")
        item.button?.setAccessibilityLabel("CamMyMac")
        item.button?.toolTip = "CamMyMac"
        item.button?.target = self
        item.button?.action = #selector(toggle)
        popover.behavior = .transient
        popover.delegate = self
        let controller = NSHostingController(rootView: CameraPanel(model: model, installer: model.installer))
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            show()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        DispatchQueue.main.async {
            self.show()
            self.model.importBackgrounds(urls)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    @objc private func toggle() {
        if popover.isShown { popover.performClose(nil) } else { show() }
    }

    private func show() {
        guard let button = item.button, !popover.isShown else { return }
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func popoverDidShow(_ notification: Notification) { model.preview(true) }
    func popoverWillClose(_ notification: Notification) { model.preview(false) }
}
