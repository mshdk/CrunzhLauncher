#if WINDOW_TEST
import AppKit

@MainActor
func checkWindow(_ menu: NSMenu) async {
    let settle = Duration.milliseconds(600)
    var failures = [String]()
    let coverFlag = "--cover"
    if CommandLine.arguments.contains(coverFlag) {
        let cover = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 520),
                             styleMask: [.titled], backing: .buffered, defer: false)
        cover.title = "CrunzhLauncher · Test"
        cover.center()
        cover.makeKeyAndOrderFront(nil)
        NSApp.activate()
        try? await Task.sleep(for: .seconds(5))
        NSApp.terminate(nil)
        return
    }

    // Exercise the real menu action without registering user shortcuts.
    menu.performActionForItem(at: 0)
    try? await Task.sleep(for: settle)
    guard let window = NSApp.windows.first(where: { $0.title == "CrunzhLauncher" }) else {
        print("FAIL missing window")
        exit(EXIT_FAILURE)
    }

    if !window.collectionBehavior.contains([.moveToActiveSpace, .fullScreenAuxiliary]) {
        failures.append("window does not follow the active Space")
    }

    enum State: CaseIterable { case closed, minimized, hidden, background }
    let other = Process()
    for state in State.allCases {
        switch state {
        case .closed: window.close()
        case .minimized: window.miniaturize(nil)
        case .hidden: NSApp.hide(nil)
        case .background:
            // Leave settings open behind the foreground app.
            other.executableURL = Bundle.main.executableURL
            other.arguments = [coverFlag]
            do { try other.run() } catch {
                print("FAIL could not launch cover window", error)
                exit(EXIT_FAILURE)
            }
            try? await Task.sleep(for: settle)
        }
        try? await Task.sleep(for: settle)
        if state == .background && (!window.isVisible || NSApp.isActive || window.occlusionState.contains(.visible)) {
            failures.append("could not put the open window in the background")
        }
        menu.performActionForItem(at: 0)
        try? await Task.sleep(for: settle)
        if !window.isVisible || window.isMiniaturized || !window.isKeyWindow || NSApp.isHidden ||
            !window.occlusionState.contains(.visible) {
            print(state, "occluded", !window.occlusionState.contains(.visible), "visible", window.isVisible, "mini", window.isMiniaturized, "key", window.isKeyWindow, "hidden", NSApp.isHidden, "active", NSApp.isActive)
            failures.append("window stayed \(state) or lacked focus")
        }
    }

    if other.isRunning { other.terminate() }
    for failure in failures { print("FAIL", failure) }
    if !failures.isEmpty { exit(EXIT_FAILURE) }
    print("PASS menu reopen, covered window, focus and Space policy")
    NSApp.terminate(nil)
}
#endif
