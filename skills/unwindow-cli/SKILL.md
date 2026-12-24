---
name: unwindow-cli
description: "Sets up and runs Unwindow's CLI edition (a shortcut or a modifier-click on any yellow button hides every window; no window of its own) via unwindow-cli: status, shortcut, yellow-button modifiers, clear the screen now, Open at Login, start, stop, silent update. Use when installing, inspecting or configuring unwindow-cli, or when asked to hide all windows and show a bare desktop."
license: MIT
compatibility: "Apple silicon Mac with Unwindow's CLI edition installed (brew install geragarazagh/tap/unwindow-cli)."
---

# Unwindow (CLI edition)

Unwindow hides every app on every Space, takes full-screen windows out of full screen and leaves only the desktop: on its shortcut (⌃⌥Esc by default) or a click on any window's yellow minimise button while holding modifiers (⌃⇧ by default). The same shortcut on the bare desktop brings back what the last press hid (after `clear` too); one app alone returns by a Dock click or ⌘Tab. The CLI edition has no window: every setting is an `unwindow-cli` command, and updates install themselves silently. The system shows it as «Unwindow» with its icon (Login Items, Activity Monitor). The windowed Unwindow (`brew install geragarazagh/tap/unwindow`) is the same app with a settings window; only one of the two is installed at a time.

## Locate the CLI

```sh
unwindow-cli --help
```

If it is missing, install with `brew install geragarazagh/tap/unwindow-cli`. If the windowed Unwindow is installed, `unwindow-cli` may be its smaller command line (only `clear` and `status`): check `--help`.

## Set it up once

```sh
unwindow-cli start              # runs in the background, nothing on screen
unwindow-cli login on           # Open at Login; shows as «Unwindow» in System Settings > General > Login Items
unwindow-cli status --json      # version, running, shortcut, yellowButton, accessibility, openAtLogin, shortcutActive, yellowButtonActive
```

The yellow-button click, full-screen windows and Finder's Minimize All need Accessibility for Unwindow: when `status` says `accessibility: no`, the user turns Unwindow on in System Settings > Privacy & Security > Accessibility (on macOS 27 «Device Control and Data Access»). The shortcut works without it.

## Commands

- `unwindow-cli status [--json]`: version, running, shortcut, yellow-button modifiers, Accessibility (`null`/unknown when Unwindow is not running or did not answer), Open at Login; in `--json` also `shortcutActive` (macOS gave Unwindow the shortcut; a key another app holds too cannot be told) and `yellowButtonActive` (the click is heard).
- `unwindow-cli shortcut [KEYS]`: prints or sets the shortcut. `⌃⌥Esc`, `ctrl+opt+esc`, `cmd+shift+k`, `F5`; it needs two modifiers, one of them ⌘, ⌥ or ⌃ (F-keys need none), and may not be one of macOS's or every app's own.
- `unwindow-cli yellow-button [MODS|off]`: prints or sets the keys held while clicking a yellow button: `⌃⇧` (default), `⌃⌘`, `⇧⌘`, `⌃⇧⌘`, `⌃`, `⇧`, `⌘`, `⌃⌥`, `⌥⇧`, `⌥⌘` (words work too: `ctrl+shift`), or `off`.
- `unwindow-cli clear [--json]`: hides every app now, as one press does (hides the user's windows: only when asked). It runs in the calling process, so full-screen windows are taken out only if the terminal has Accessibility. Exit 0 when nothing is left, else 1, with `--json` too (`windowsLeft`, `fullScreenWindowsLeft`).
- `unwindow-cli login on|off`: Open at Login. Run `login on` again after `brew upgrade --greedy`, which moves the app. If macOS asks for approval, the user turns Unwindow on in System Settings > General > Login Items & Extensions.
- `unwindow-cli start` / `unwindow-cli stop`: start in the background / quit.
- `unwindow-cli update`: check for an update now (Unwindow must be running, else exit 1); a found one installs and Unwindow restarts by itself. It also checks daily on its own.
- `unwindow-cli --version`, `--help`. Unknown flags exit 1.

## Customizing & rebuilding from source

Clone `https://github.com/geragarazagh/unwindow-cli`, read `AGENTS.md`, change `Clear.run` in `main.swift`, run `./build` (Xcode Command Line Tools are enough for an ad-hoc build).
