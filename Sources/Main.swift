import SwiftUI
import Combine

@main
@MainActor
private final class Launcher: NSObject, NSApplicationDelegate {
    private let model = LauncherController()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var window: NSWindow?
    private var subscriptions = Set<AnyCancellable>()

    static func main() {
        let app = NSApplication.shared
        #if WINDOW_TEST
        app.setActivationPolicy(.accessory)
        #endif
        let delegate = Launcher()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.image = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "CrunzhLauncher")
        let menu = NSMenu()
        menu.addItem(withTitle: "CrunzhLauncher…", action: #selector(showFromMenu), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Quit CrunzhLauncher"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu

        // Provide standard text editing shortcuts in the settings window.
        let main = NSMenu()
        let edit = NSMenu(title: String(localized: "Edit"))
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)
        for (title, action, key) in [(String(localized: "Cut"), "cut:", "x"), (String(localized: "Copy"), "copy:", "c"),
                                     (String(localized: "Paste"), "paste:", "v"), (String(localized: "Select All"), "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        NSApp.mainMenu = main

        model.$message.compactMap { $0 }.receive(on: DispatchQueue.main).sink { message in
            let alert = NSAlert()
            alert.messageText = "CrunzhLauncher"
            alert.informativeText = message
            NSApp.activate()
            alert.runModal()
        }.store(in: &subscriptions)
        model.$fileError.sink { [weak self] error in
            self?.item.button?.appearsDisabled = error != nil
            self?.item.button?.toolTip = error ?? "CrunzhLauncher"
        }.store(in: &subscriptions)
        #if WINDOW_TEST
        Task { await checkWindow(menu) }
        #else
        model.start()
        if model.config.shortcuts.isEmpty { show() }
        #endif
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    @objc private func showFromMenu() {
        // Let the status menu finish closing before requesting focus.
        DispatchQueue.main.async { self.show() }
    }

    private func show() {
        if window == nil {
            let panel = NSWindow(contentViewController: NSHostingController(rootView: LauncherView(model: model)))
            panel.title = "CrunzhLauncher"
            panel.setContentSize(NSSize(width: 560, height: 420))
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            panel.center()
            window = panel
        }

        // Bring settings forward even when another app owns focus.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
