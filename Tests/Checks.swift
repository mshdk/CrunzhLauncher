import AppKit

@main
@MainActor
private enum Checks {
    private static func reject(_ action: () throws -> Void) {
        do { try action() } catch { return }
        fatalError("Expected rejection")
    }

    static func main() async throws {
        // Check both languages include the same messages and format arguments.
        let english = try strings("en")
        let danish = try strings("da")
        precondition(english.keys == danish.keys)
        for (key, value) in english {
            precondition(value.components(separatedBy: "%@").count ==
                         danish[key]?.components(separatedBy: "%@").count)
        }
        print("PASS English and Danish translations")

        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let store = ConfigStore(directory: directory)
        defer { try? FileManager.default.removeItem(at: directory) }

        let obsidian = try BindingRule("opt+o", .app, "md.obsidian")
        let safari = try BindingRule("opt+s", .app, "com.apple.Safari")
        let apps = Config(shortcuts: [obsidian, safari])
        let all = try Config(shortcuts: [obsidian, safari,
            BindingRule("cmd+opt+g", .url, "https://github.com"),
            BindingRule("opt+d", .folder, "~/Downloads"),
            BindingRule("ctrl+shift+t", .command, "true")])
        let normalized = try Chord("CMD+opt+G")
        precondition(normalized.text == "opt+cmd+g")
        for key in ["s", "shift+s", "cmd+cmd+s", "foo+o", "opt+"] {
            reject { _ = try Chord(key) }
        }
        reject { _ = try BindingRule("opt+a", .url, "example.com") }
        reject { _ = try BindingRule("opt+a", .folder, "relative") }
        reject { _ = try BindingRule("opt+a", .command, "") }
        reject { _ = try Config(shortcuts: [safari, safari]).validated() }
        var changes = 0
        try store.start { changes += 1 }
        try store.save(all)
        try await Task.sleep(for: .milliseconds(350))
        let loaded = try store.load()
        precondition(changes > 0 && loaded == all)
        changes = 0
        try JSONEncoder().encode(apps).write(to: store.file)
        try await Task.sleep(for: .milliseconds(350))
        let edited = try store.load()
        precondition(changes > 0 && edited == apps)
        precondition(edited.terminal == .apple)
        for app in TerminalApp.allCases {
            var selected = edited
            selected.terminalApp = app
            try store.save(selected)
            let restored = try store.load()
            precondition(restored.terminal == app && restored.shortcuts == apps.shortcuts)
        }
        print("PASS terminal selection and legacy default")
        for json in ["{", "{}", #"{"shortcuts":[{"key":"opt+t","app":"a","command":"b"}]}"#] {
            try Data(json.utf8).write(to: store.file)
            reject { _ = try store.load() }
        }
        print("PASS configuration, validation, atomic and in-place edits")

        let json = Data(#"{"key":"opt+h","terminal":"htop"}"#.utf8)
        guard let interactive = try? JSONDecoder().decode(BindingRule.self, from: json),
              interactive.kind.rawValue == "terminal", interactive.value == "htop" else {
            print("FAIL interactive htop shortcut")
            exit(EXIT_FAILURE)
        }

        let actions = ActionService()
        let useITerm = CommandLine.arguments.contains("--iterm")
        if useITerm || CommandLine.arguments.contains("--terminal") {
            // Verify Terminal supplies a TTY and can find Homebrew tools.
            let result = directory.appending(path: "version")
            let app: TerminalApp = useITerm ? .iterm : .apple
            let program = useITerm ? "iTerm.app" : "Apple_Terminal"
            let probe = """
            [[ -t 0 && -t 1 && $TERM_PROGRAM == \(program) ]] || exit 1
            if [[ -n $NO_COLOR ]]; then
                echo NO_COLOR > '\(result.path)'
            else
                htop --version > '\(result.path)'
            fi
            """
            try await actions.run(BindingRule("opt+h", interactive.kind, probe), in: app)
            for _ in 0..<50 {
                if FileManager.default.fileExists(atPath: result.path) { break }
                try await Task.sleep(for: .milliseconds(200))
            }
            guard let version = try? String(contentsOf: result, encoding: .utf8),
                  version.contains("htop") else {
                print("FAIL terminal, color environment or htop")
                exit(EXIT_FAILURE)
            }
            print("PASS", app.rawValue, "TTY", version)
        }
        // Finder launches apps without Homebrew on PATH.
        if FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/htop") {
            let path = getenv("PATH").map { String(cString: $0) } ?? ""
            setenv("PATH", "/usr/bin:/bin:/usr/sbin:/sbin", 1)
            defer { setenv("PATH", path, 1) }
            do {
                try await actions.run(BindingRule("opt+h", .command, "htop --version"))
            } catch {
                print("FAIL Homebrew lookup", error.localizedDescription)
                exit(EXIT_FAILURE)
            }
        }
        try await actions.run(BindingRule("opt+t", .command, "true"))
        do {
            try await actions.run(BindingRule("opt+t", .command, "exit 7"))
            fatalError("Expected shell error")
        } catch { precondition(error.localizedDescription.contains("7")) }
        print("PASS shell success and failure")

        guard CommandLine.arguments.contains("--hotkeys") else { return }
        _ = NSApplication.shared
        let first = ShortcutService()
        let second = ShortcutService()
        try first.start()
        try second.start()
        try first.apply(apps)
        reject { try second.apply(apps) }
        try first.apply(Config(shortcuts: []))
        reject { try first.apply(apps) { throw Problem("Write failed") } }
        try second.apply(apps)
        print("PASS ⌥O, ⌥S, conflict, release and rollback")
    }

    private static func strings(_ language: String) throws -> [String: String] {
        let file = URL(fileURLWithPath: "Resources/\(language).lproj/Localizable.strings")
        return try PropertyListDecoder().decode([String: String].self, from: Data(contentsOf: file))
    }
}
