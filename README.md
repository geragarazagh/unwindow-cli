<picture><source media="(prefers-color-scheme: dark)" srcset="docs/icon-github-dark.png"><img src="docs/icon-github.png" width="128" alt="Unwindow icon"></picture>

# Unwindow CLI

Window hider for Mac without a window, set from the command line by a person or an agent: a shortcut or a modifier-click on a minimize button hides every window on every Space, full screen included.

Apple silicon.

## Install

```sh
brew install geragarazagh/tap/unwindow-cli
unwindow-cli start
unwindow-cli login on
```

Or download [`Unwindow.dmg`](https://github.com/geragarazagh/unwindow-cli/releases/latest/download/Unwindow.dmg); the command is then `/Applications/Unwindow.app/Contents/MacOS/Unwindow`.

For the yellow button and full-screen windows, turn Unwindow on in System Settings > Privacy & Security > Accessibility.

## Commands

```text
Usage: unwindow-cli status [--json]           prints version, running state, shortcut, yellow-button
                                          modifiers, Accessibility and Open at Login
       unwindow-cli shortcut [KEYS]           prints or sets the shortcut, e.g. ⌃⌥Esc, ctrl+opt+esc, cmd+shift+F5
       unwindow-cli yellow-button [MODS|off]  prints or sets the keys to hold while clicking any window's
                                          yellow button: ⌃⇧ (default), ⌃⌘, ⇧⌘, ⌃⇧⌘, ⌃, ⇧, ⌘, ⌃⌥, ⌥⇧, ⌥⌘
       unwindow-cli clear [--json]            hides every app now, as the shortcut does, and prints what it did
       unwindow-cli login on|off              turns Open at Login on or off
       unwindow-cli start | stop              starts Unwindow in the background / quits it
       unwindow-cli update                    checks for an update now and installs it silently
       unwindow-cli --version | --help
```

The same app with its window: [Unwindow](https://github.com/geragarazagh/unwindow).
