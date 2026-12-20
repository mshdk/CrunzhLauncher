import AppKit
import ServiceManagement

private extension TerminalApp {
    var bundleID: String {
        switch self {
        case .apple: "com.apple.Terminal"
        case .iterm: "com.googlecode.iterm2"
        case .ghostty: "com.mitchellh.ghostty"
        case .warp: "dev.warp.Warp-Stable"
        }
    }
}

@MainActor
struct ActionService {
    private let workspace = NSWorkspace.shared
    private static let brewPaths = "/opt/homebrew/bin:/usr/local/bin"

    private func appURL(_ id: String) -> URL? {
        workspace.urlForApplication(withBundleIdentifier: id)
    }

    func appInfo(_ id: String) -> (name: String, icon: NSImage)? {
        // Resolve once so the name and icon match the same installation.
        guard let url = appURL(id) else { return nil }
        return (url.deletingPathExtension().lastPathComponent, workspace.icon(forFile: url.path))
    }

    func choose(_ kind: Kind) throws -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = kind == .folder
        panel.canChooseFiles = kind == .app
        if kind == .app {
            panel.allowedContentTypes = [.applicationBundle]
            panel.directoryURL = URL.applicationDirectory
        }
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        if kind == .folder { return url.path }
        guard let id = Bundle(url: url)?.bundleIdentifier else {
            throw Problem("The app has no bundle ID.")
        }
        return id
    }

    func open(_ url: URL) throws {
        guard workspace.open(url) else { throw Problem("Can't open \(url.absoluteString).") }
    }

    func installed(_ terminal: TerminalApp) -> Bool {
        appURL(terminal.bundleID) != nil
    }

    func run(_ rule: BindingRule, in terminalApp: TerminalApp = .apple) async throws {
        switch rule.kind {
        case .app:
            if workspace.frontmostApplication?.bundleIdentifier == rule.value { return }
            guard let url = appURL(rule.value) else {
                throw Problem("Couldn't find the app \(rule.value).")
            }
            let options = NSWorkspace.OpenConfiguration()
            options.activates = true
            try await workspace.openApplication(at: url, configuration: options)
        case .folder:
            let path = (rule.value as NSString).expandingTildeInPath
            var directory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &directory),
                  directory.boolValue else { throw Problem("The folder \(path) doesn't exist.") }
            try open(URL(fileURLWithPath: path))
        case .url:
            guard let url = URL(string: rule.value) else { throw Problem("Invalid URL.") }
            try open(url)
        case .command:
            try await shell(rule.value)
        case .terminal:
            try await terminal(rule.value, in: terminalApp)
        }
    }

    private func terminal(_ command: String, in terminalApp: TerminalApp) async throws {
        guard let app = appURL(terminalApp.bundleID) else {
            throw Problem("Couldn't find \(terminalApp.rawValue). Choose another terminal.")
        }

        // Drop inherited NO_COLOR so interactive tools use the terminal palette.
        let file = URL.temporaryDirectory.appending(path: "CrunzhLauncher-\(UUID()).command")
        let script = """
        #!/bin/zsh
        /bin/rm -f -- "$0"
        cd "$HOME" || exit
        unset NO_COLOR
        export PATH="$PATH:\(Self.brewPaths)"
        \(command)
        """
        let ownerOnly = NSNumber(value: S_IRWXU)
        guard FileManager.default.createFile(atPath: file.path, contents: Data(script.utf8),
                                             attributes: [.posixPermissions: ownerOnly]) else {
            throw Problem("Couldn't create the terminal command.")
        }
        do {
            try await workspace.open([file], withApplicationAt: app, configuration: .init())
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    private func shell(_ command: String) async throws {
        try await withCheckedThrowingContinuation { (result: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-c", command]
            // Keep the user's search order and include Homebrew for GUI launches.
            var environment = ProcessInfo.processInfo.environment
            let path = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
            environment["PATH"] = "\(path):\(Self.brewPaths)"
            process.environment = environment
            process.currentDirectoryURL = .homeDirectory
            process.standardInput = FileHandle.nullDevice
            process.terminationHandler = { finished in
                if finished.terminationStatus == EXIT_SUCCESS {
                    result.resume()
                } else {
                    result.resume(throwing: Problem("Command failed (\(String(finished.terminationStatus)))."))
                }
            }
            do { try process.run() } catch { result.resume(throwing: error) }
        }
    }
}

struct LoginService {
    var enabled: Bool { SMAppService.mainApp.status == .enabled }

    func toggle() throws {
        if enabled {
            try SMAppService.mainApp.unregister()
            return
        }
        try SMAppService.mainApp.register()
        if SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}
