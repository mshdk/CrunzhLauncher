import Foundation
import Carbon

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ message: String.LocalizationValue) { errorDescription = String(localized: message) }
}

struct Chord: Hashable {
    private static let keys = [
        "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D,
        "e": kVK_ANSI_E, "f": kVK_ANSI_F, "g": kVK_ANSI_G, "h": kVK_ANSI_H,
        "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L,
        "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P,
        "q": kVK_ANSI_Q, "r": kVK_ANSI_R, "s": kVK_ANSI_S, "t": kVK_ANSI_T,
        "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
        "y": kVK_ANSI_Y, "z": kVK_ANSI_Z, "0": kVK_ANSI_0, "1": kVK_ANSI_1,
        "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4, "5": kVK_ANSI_5,
        "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        "space": kVK_Space, "left": kVK_LeftArrow, "right": kVK_RightArrow,
        "up": kVK_UpArrow, "down": kVK_DownArrow, "return": kVK_Return
    ]
    private static let modifiers = [
        ("ctrl", controlKey, "⌃"), ("opt", optionKey, "⌥"),
        ("shift", shiftKey, "⇧"), ("cmd", cmdKey, "⌘")
    ]

    let code: UInt32
    let mask: UInt32

    init(_ text: String) throws {
        let parts = text.lowercased().components(separatedBy: "+")
        guard let last = parts.last, let key = Self.keys[last] else {
            throw Problem("Unknown key in \(text).")
        }

        var flags = 0
        for part in parts.dropLast() {
            guard let (_, bit, _) = Self.modifiers.first(where: { $0.0 == part }),
                  flags & bit == 0 else { throw Problem("Invalid shortcut: \(text)") }
            flags |= bit
        }
        try self.init(code: UInt32(key), mask: UInt32(flags))
    }

    init(code: UInt32, mask: UInt32) throws {
        guard Self.keys.values.contains(Int(code)),
              mask & UInt32(controlKey | optionKey | cmdKey) != 0 else {
            throw Problem("Use ⌃, ⌥ or ⌘ with A–Z, 0–9, an arrow key, Space or Return.")
        }
        self.code = code
        self.mask = mask
    }

    private var name: String { Self.keys.first { $0.value == Int(code) }!.key }
    private var active: [(String, Int, String)] {
        Self.modifiers.filter { Int(mask) & $0.1 != 0 }
    }
    var text: String { (active.map { $0.0 } + [name]).joined(separator: "+") }
    var label: String { active.map { $0.2 }.joined() + name.uppercased() }
}

enum Kind: String, CaseIterable {
    case app, url, folder, command, terminal

    var title: String {
        switch self {
        case .app: "App"
        case .url: "URL"
        case .folder: String(localized: "Folder")
        case .command: String(localized: "Command")
        case .terminal: String(localized: "Terminal Command")
        }
    }
}

struct BindingRule: Codable, Equatable, Identifiable {
    let id: Chord
    let kind: Kind
    let value: String

    init(_ key: String, _ kind: Kind, _ value: String) throws {
        id = try Chord(key)
        self.kind = kind
        self.value = value
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Problem("Enter a target for \(key).")
        }
        switch kind {
        case .url:
            guard URL(string: value, encodingInvalidCharacters: false)?.scheme != nil else {
                throw Problem("Enter a full URL, such as https://github.com.")
            }
        case .folder:
            guard (value as NSString).expandingTildeInPath.hasPrefix("/") else {
                throw Problem("The folder path must start with / or ~/.")
            }
        default: break
        }
    }

    init(from decoder: Decoder) throws {
        var fields = try [String: String](from: decoder)
        guard let key = fields.removeValue(forKey: "key"), fields.count == 1,
              let target = fields.first, let kind = Kind(rawValue: target.key) else {
            throw Problem("Each shortcut needs a key and exactly one target.")
        }
        try self.init(key, kind, target.value)
    }

    func encode(to encoder: Encoder) throws {
        try ["key": id.text, kind.rawValue: value].encode(to: encoder)
    }
}

enum TerminalApp: String, Codable, CaseIterable {
    case apple = "Terminal"
    case iterm = "iTerm2"
    case ghostty = "Ghostty"
    case warp = "Warp"
}

struct Config: Codable, Equatable {
    var shortcuts: [BindingRule]
    var terminalApp: TerminalApp?

    // Older configurations use Apple's Terminal.
    var terminal: TerminalApp { terminalApp ?? .apple }

    func validated() throws -> Self {
        var seen = Set<Chord>()
        for rule in shortcuts where !seen.insert(rule.id).inserted {
            throw Problem("\(rule.id.label) is assigned more than once.")
        }
        return self
    }
}

final class ConfigStore {
    let file: URL
    private var directorySource: DispatchSourceFileSystemObject?
    private var fileSource: DispatchSourceFileSystemObject?


    init(directory: URL = URL.homeDirectory.appending(path: ".config/crunzhlauncher")) {
        file = directory.appending(path: "config.json")
    }

    func start(_ changed: @escaping () -> Void) throws {
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: file.path) {
            try save(Config(shortcuts: []))
        }

        // Watch the directory so atomic replacements stay visible.
        directorySource = try watch(directory) { [weak self] in
            guard let self else { return }
            fileSource?.cancel()
            fileSource = try? watch(file, changed)
            changed()
        }
        fileSource = try watch(file, changed)
    }

    private func watch(_ url: URL, _ changed: @escaping () -> Void) throws -> DispatchSourceFileSystemObject {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { throw Problem("Can't watch \(url.path).") }
        let watcher = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        watcher.setCancelHandler { close(fd) }
        var pending: DispatchWorkItem?
        watcher.setEventHandler {
            pending?.cancel()
            let task = DispatchWorkItem(block: changed)
            pending = task
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100), execute: task)
        }
        watcher.resume()
        return watcher
    }

    deinit {
        directorySource?.cancel()
        fileSource?.cancel()
    }

    func load() throws -> Config {
        let data = try Data(contentsOf: file)
        do {
            return try JSONDecoder().decode(Config.self, from: data).validated()
        } catch is DecodingError {
            throw Problem("Check the JSON syntax and the shortcuts field in config.json.")
        }
    }

    func save(_ config: Config) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(config.validated()).write(to: file, options: .atomic)
    }
}
