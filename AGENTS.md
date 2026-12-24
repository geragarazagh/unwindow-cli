# AGENTS.md — Unwindow (CLI edition)

Unwindow with no window: one shortcut (⌃⌥Esc by default), or a modifier-click (⌃⇧ by default) on any window's yellow
minimise button, hides every app on every Space, takes full-screen windows out of full screen and leaves only the
desktop; the shortcut pressed again there brings them back, a Dock click or ⌘Tab one app. Every setting is an `unwindow-cli` command and Sparkle updates install
silently. The windowed Unwindow is a separate repo (geragarazagh/unwindow); this one is a copy of its source with the
window cut out: `main.swift`'s `Clear`/`FullScreen`/Finder code and `yellow.swift` are the same code, and a fix there
goes into both. Plain Swift + AppKit + Carbon `RegisterEventHotKey`. No Xcode project; `./build` compiles directly with
`swiftc`.

## Architecture

- `main.swift` — `Clear.run` (one press), `FullScreen` (the undocumented calls, looked up with `dlsym`), Finder's windows
  minimized (Minimize All through Accessibility, else AppleScript), the `App` delegate: registers the shortcut, starts
  the yellow-button tap and the updater, answers `unwindow-cli`'s state/reload requests (a distributed notification).
- `back.swift` — what a press on a bare desktop brings back: the decision and its memory, over plain numbers (no AppKit). `main.swift` keeps it in the settings (`cleared`): it outlives a restart and is shared with `unwindow-cli clear`.
- `hotkey.swift` — the shortcut as the windowed `window.swift` keeps it (`key`/`mods` in UserDefaults, validated on
  load), its title, the parser for typed shortcuts (`⌃⌥Esc`, `ctrl+opt+esc`), the macOS-conflict check, Carbon hot key.
- `yellow.swift` — the yellow-button click: an active `CGEventTap` on the mouse on its own thread, Accessibility
  hit-testing for `AXMinimizeButton`, the click swallowed; the modifiers in UserDefaults `clickMods` (0 = off).
- `cli.swift` — `unwindow-cli` (`status [--json]`, `shortcut [KEYS]`, `yellow-button [MODS|off]`, `clear [--json]`,
  `login on|off`, `start`, `stop`, `update`, `--version`, `--help`); Open at Login as a launchd job running the app with `KeepAlive {Crashed}` (restarted after a crash, not after a clean quit) and `joinLoginJob()`, which keeps the running copy the job's own (any other launch kickstarts the job and exits; `login on`/`off` quit the running copy cleanly first, since unregistering kills the job's copy by signal). A setting is written to the app's defaults, then the running app is asked to read them again and answers
  whether the shortcut registered and whether it has Accessibility.
- `updates.swift` — Sparkle 2.10.1 with a user driver that shows nothing: automatic download, installed at once through
  `updater(_:willInstallUpdateOnQuit:immediateInstallationBlock:)`; `unwindow-cli update` asks the running app over a
  distributed notification (with an id; requests without one are ignored, replies carry it) and prints its replies.
- `icon/` — the icon pictures (light.png, dark.png, tinted.png) and `icon/src/`, which draws them (the windowed repo's, unchanged).

## Build

- `./build` — ad-hoc signed `Unwindow.app` (`-target arm64-apple-macos13.0`, LSUIElement). Works with Command Line Tools
  alone (`iconutil` fallback); full Xcode for `Assets.car` (required when `SIGN_ID` is set). `VERSION=… FEED=… ./build`
  only for a local update test.
- Release: `~/.local/share/signing/release .` (Developer ID, notarised DMG, `appcast.xml` for
  `releases/latest/download/appcast.xml` of this repo).

## Invariants

- **Permissions**: the shortcut needs none. Accessibility (Apple's prompt, asked when `yellow-button` sets modifiers
  without it, at the first press and at the first full-screen window) runs the yellow-button tap, takes full-screen windows out of full screen and presses
  Finder's Minimize All; without it everything else is still hidden. Automation (Finder) only as the fallback for
  Finder's windows; the `com.apple.security.automation.apple-events` entitlement is added by `./build`.
- **No window, ever**: no NSWindow/NSAlert code; with no command it just runs in the background; unknown `--flags` exit 1.
- **Same bundle id as the windowed Unwindow** (`com.geragaraza.unwindow`): settings and the Accessibility grant carry
  over; the two are alternatives (cask `conflicts_with`), never installed together.
- **Settings never written for Sparkle**: automatic updates come from Info.plist only, so the windowed edition, sharing
  the defaults domain, stays asking.
- **Not in /Applications**: installed where Spotlight does not index apps (Homebrew's Caskroom, `~/.local`), shown in
  Login Items by its name and icon.
- **Testing**: a press hides every app on the Mac it runs on; on a working Mac note the front app and the visible apps
  first and bring them back after.
