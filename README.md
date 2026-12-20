# CrunzhLauncher

Global keyboard shortcuts for macOS 15.2+. Built with SwiftUI and AppKit.
Requires Xcode Command Line Tools. No package dependencies.

```sh
make test
make run
```

Run `./Scripts/install.sh` to build and install or update
`/Applications/CrunzhLauncher.app`. Quit any running copy before
opening the installed version.

The app follows your macOS language preferences and supports English
and Danish. English is the fallback.

Open the lightning bolt in the menu bar. Click **Add Shortcut**, select
an action, click **Record Shortcut**, press the shortcut, then click **Save**.
Click a shortcut to edit it. Closing the window keeps the launcher running.

## Configuration

Edit `~/.config/crunzhlauncher/config.json` or use the window.
The file starts empty. Both editors use the same file. Invalid edits
keep the previous shortcuts active until corrected.

```json
{
  "terminalApp": "iTerm2",
  "shortcuts": [
    { "key": "opt+o", "app": "md.obsidian" },
    { "key": "opt+s", "app": "com.apple.Safari" },
    { "key": "opt+g", "url": "https://github.com" },
    { "key": "opt+d", "folder": "~/Downloads" },
    { "key": "opt+h", "terminal": "htop" },
    { "key": "ctrl+shift+t", "command": "date | pbcopy" }
  ]
}
```

Use at least one of `opt`, `ctrl`, `cmd`, optionally with `shift`.
Keys use physical US positions for A–Z, 0–9, `space`, `return` and
`left`, `right`, `up`, `down`. Global shortcuts replace normal typing
of those combinations, including Option characters.

App shortcuts use bundle IDs. A focused app stays focused.
The **Terminal** picker applies to all interactive commands. Choose
`Terminal` (default), `iTerm2`, `Ghostty` or `Warp` in `terminalApp`.
Under **Command**, check **Run in Terminal** for interactive tools like
`htop` (`terminal`). Leave it unchecked for background tasks (`command`).
Both run with your privileges using zsh in your home directory, with
Homebrew on PATH. Review commands before using shared configurations.

## Local checks and packaging

`make test` checks JSON, file watching and shell actions.
`.build/tests --hotkeys` also briefly registers ⌥O and ⌥S.
Quit other apps using those shortcuts before this test.

`make archive` creates a locally signed ZIP in `.build`.
For a public Apple Silicon release, build on arm64 with a Developer ID
and a configured notarytool profile. Set REPO to the GitHub owner/repo.

```sh
make -B archive IDENTITY="$DEVELOPER_ID"
xcrun notarytool submit .build/CrunzhLauncher.zip --keychain-profile "$PROFILE" --wait
# Continue only after acceptance.
xcrun stapler staple .build/CrunzhLauncher.app
make archive
sh Scripts/cask.sh "$REPO" > .build/crunzhlauncher.rb
```

Publish the final ZIP under the tag matching Info.plist (e.g. v1.0.0).
Place the generated cask in the tap's Casks directory.

## License

[MIT License](LICENSE) © 2026 Martin Schultz
