private typealias ViewState<Value> = SwiftUI.State<Value>
import SwiftUI

private struct Draft: Identifiable {
    let id = UUID()
    let original: BindingRule?
}

struct LauncherView: View {
    @ObservedObject var model: LauncherController
    @ViewState private var draft: Draft?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Shortcuts").font(.title2.bold())
                Spacer()
                Button("Add Shortcut", systemImage: "plus") {
                    draft = Draft(original: nil)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("n")
                .disabled(model.fileError != nil)
            }.padding()
            Divider()
            if let error = model.fileError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).padding()
            }
            List(model.config.shortcuts) { rule in
                let details = model.details(rule)
                HStack(spacing: 12) {
                    Group {
                        if let icon = details.icon {
                            Image(nsImage: icon).renderingMode(.original)
                                .resizable().scaledToFit()
                        } else {
                            Image(systemName: rule.kind.icon).foregroundStyle(.tint)
                                .font(.title2)
                        }
                    }
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading) {
                        Text(details.name).font(.headline).lineLimit(1)
                        Text(rule.kind.title).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(rule.id.label) { draft = Draft(original: rule) }
                        .help("Edit Shortcut")
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        do { try model.update(rule.id, with: nil) }
                        catch { model.message = error.localizedDescription }
                    }.labelStyle(.iconOnly).buttonStyle(.borderless)
                }
                .padding(.vertical, 5)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { draft = Draft(original: rule) }
                .disabled(model.fileError != nil)
            }
            .overlay {
                if model.config.shortcuts.isEmpty {
                    ContentUnavailableView("No Shortcuts", systemImage: "keyboard",
                        description: Text("Try ⌥O for Obsidian or ⌥S for Safari."))
                }
            }
            Divider()
            HStack {
                Picker("Terminal", selection: Binding(get: { model.config.terminal },
                    set: model.selectTerminal)) {
                    ForEach(TerminalApp.allCases, id: \.self) { app in
                        Text(app.rawValue).tag(app).disabled(!model.installed(app))
                    }
                }
                .fixedSize()
                .disabled(model.fileError != nil)
                Spacer()
                Toggle("Open at Login", isOn: Binding(get: { model.loginEnabled },
                    set: { _ in model.toggleLogin() }))
                Spacer()
                Button("Open config.json", systemImage: "doc.text") { model.openFile() }
            }.padding()
        }
        .frame(minWidth: 480, minHeight: 340)
        .sheet(item: $draft) { item in Editor(model: model, original: item.original) }
    }
}

private extension Kind {
    var icon: String {
        switch self {
        case .app: "app"
        case .url: "link"
        case .folder: "folder"
        case .command, .terminal: "terminal"
        }
    }

    var hint: String {
        switch self {
        case .app: String(localized: "Bundle ID, e.g. com.apple.Safari")
        case .url: "https://github.com"
        case .folder: "~/Downloads"
        case .command: "date | pbcopy"
        case .terminal: "htop"
        }
    }
}

private struct Editor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: LauncherController
    let original: BindingRule?
    @ViewState private var kind: Kind = .app
    @ViewState private var inTerminal = false
    @ViewState private var value = ""
    @ViewState private var key: Chord?
    @ViewState private var error: String?

    private var target: Kind {
        kind == .command && inTerminal ? .terminal : kind
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            let title: LocalizedStringKey = original == nil ? "New Shortcut" : "Edit Shortcut"
            Text(title).font(.title2.bold())
            Picker("Action", selection: Binding(get: { kind }, set: {
                kind = $0
                value = ""
            })) {
                ForEach(Kind.allCases.filter { $0 != .terminal }, id: \.self) { Text($0.title).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            HStack {
                TextField(target.hint, text: $value)
                if kind == .app || kind == .folder {
                    Button("Choose…") {
                        model.stopRecording()
                        do {
                            if let selected = try model.choose(kind) { value = selected }
                        } catch { self.error = error.localizedDescription }
                    }
                }
            }
            if kind == .command {
                Toggle("Run in Terminal", isOn: $inTerminal).toggleStyle(.checkbox)
                let hint: LocalizedStringKey = inTerminal
                    ? "Opens \(model.config.terminal.rawValue) for interactive commands like htop."
                    : "Runs in the background without a terminal."
                Text(hint).foregroundStyle(.secondary)
            }
            HStack {
                Text("Keyboard Shortcut")
                Spacer()
                let prompt = model.recording ? String(localized: "Press shortcut…")
                    : key?.label ?? String(localized: "Record Shortcut")
                Button(prompt) {
                    if model.recording { model.stopRecording() }
                    else { model.record { key = $0 } }
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    guard let key else { return }
                    do {
                        try model.update(original?.id, with: BindingRule(key.text, target, value))
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
                .disabled(key == nil || value.isEmpty || model.recording || model.fileError != nil)
            }
        }
        .padding(24).frame(width: 450)
        .onAppear {
            inTerminal = original?.kind == .terminal
            kind = inTerminal ? .command : original?.kind ?? .app
            value = original?.value ?? ""
            key = original?.id
        }
        .onDisappear { model.stopRecording() }
    }
}
