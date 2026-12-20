import Carbon
import AppKit
import Combine

@MainActor
final class LauncherController: ObservableObject {
    private let store = ConfigStore()
    private let service = ShortcutService()
    private let actions = ActionService()
    private let login = LoginService()
    private var monitor: Any?
    private var capture: ((Chord) -> Void)?
    @Published private(set) var config = Config(shortcuts: [])
    @Published private(set) var fileError: String?
    @Published private(set) var recording = false
    @Published private(set) var loginEnabled = false
    @Published var message: String?

    func start() {
        loginEnabled = login.enabled
        service.pressed = { [weak self] key in self?.handle(key) }
        do {
            try service.start()
            try store.start { [weak self] in self?.reload() }
            reload()
        } catch { fileError = error.localizedDescription }
    }

    private func reload() {
        do {
            let next = try store.load()
            if next != config {
                try service.apply(next)
                config = next
            }
            fileError = nil
        } catch { fileError = error.localizedDescription }
    }

    func update(_ old: Chord?, with new: BindingRule?) throws {
        var next = config
        if let old {
            guard let index = next.shortcuts.firstIndex(where: { $0.id == old }) else {
                throw Problem("This shortcut no longer exists.")
            }
            if let new { next.shortcuts[index] = new } else { next.shortcuts.remove(at: index) }
        } else if let new {
            next.shortcuts.append(new)
        }
        try save(next)
    }

    func installed(_ app: TerminalApp) -> Bool { actions.installed(app) }

    func selectTerminal(_ app: TerminalApp) {
        var next = config
        next.terminalApp = app
        do { try save(next) } catch { message = error.localizedDescription }
    }

    private func save(_ next: Config) throws {
        guard try store.load() == config else {
            reload()
            throw Problem("The file has changed. Try again.")
        }
        try service.apply(next) { try store.save(next) }
        config = next
    }

    private func handle(_ key: Chord) {
        if let capture {
            capture(key)
            stopRecording()
            return
        }
        guard let rule = config.shortcuts.first(where: { $0.id == key }) else { return }
        Task {
            do { try await actions.run(rule, in: config.terminal) }
            catch { message = "\(key.label) · \(error.localizedDescription)" }
        }
    }

    func record(_ receive: @escaping (Chord) -> Void) {
        stopRecording()
        capture = receive
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.isARepeat { return nil }
            if event.keyCode == kVK_Escape {
                self?.stopRecording()
                return nil
            }
            do { self?.handle(try Chord(event: event)) }
            catch {
                self?.stopRecording()
                self?.message = error.localizedDescription
            }
            return nil
        }
    }

    func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        capture = nil
        recording = false
    }

    func choose(_ kind: Kind) throws -> String? { try actions.choose(kind) }

    func details(_ rule: BindingRule) -> (name: String, icon: NSImage?) {
        guard rule.kind == .app, let app = actions.appInfo(rule.value) else {
            return (rule.value, nil)
        }
        return (app.name, app.icon)
    }

    func openFile() {
        do { try actions.open(store.file) } catch { message = error.localizedDescription }
    }

    func toggleLogin() {
        do { try login.toggle() } catch { message = error.localizedDescription }
        loginEnabled = login.enabled
    }
}
