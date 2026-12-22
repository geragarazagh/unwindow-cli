# REVIEW-1222: unwindow-cli

Review of main of 2026-12-22, part 10 (unwindow, unwindow-cli, holdq, holdq-cli). **Stopped by the owner on 2026-12-22, unfinished.** Nothing in the code is changed on this branch.

## State

- Read: every shipped Swift file, the build script, README, AGENTS.md and the skill, by the main reader and by eight separate passes (files, concurrency, odd input, security, resources, macOS versions and displays, accessibility, update and install).
- Found: 24 suspected faults below, worst first. 35 in all four repos together.
- **Not done:** the second reading that tries to refute each fault, all fixes, all tests, the review of the diff. So every line below is a suspicion with its evidence, not a confirmed fault.
- Not built, not run: no Mac here, and no Swift code was compiled. Nothing is fixed.
- When this part is taken up again: refute each item first, then fix, one commit per fault. Code shared by a windowed app and its CLI edition gets the same fix in both.

## Found, not fixed (stopped before the fixes)

### 1. Switching Accessibility off while Unwindow runs may block left clicks on the whole Mac

- Where: yellow.swift:141-147, 160-165, 43, 61
- Trigger: Unwindow has Accessibility and its tap is running; in System Settings the person switches it off or removes it with "−". Setting the button row to Off does not help: the tap stays enabled.
- What the user sees: Left clicks stop or lag in every app, System Settings included; some reports needed a restart of the Mac.
- Smallest fix: Notice the loss (the Darwin notification com.apple.tcc.access.changed, or a throwaway .defaultTap tapCreate that returns nil; not AXIsProcessTrusted, which can stay true), then disable and CFMachPortInvalidate the tap and set port = nil. Do not re-enable blindly at :164. Disable the tap when the modifiers are Off.
- How sure: Missing teardown: certain, from the code. The freeze: reported for the same kind of tap (Apple forums 735204, 844416, 744440; cjpais/Handy 1281), not tried with Unwindow. Test in a VM.
- Also in: unwindow

### 2. macOS 27.3: the permission is no longer asked for, and a "Choose Apps" grant looks like a full one

- Where: yellow.swift:43, 61, 102-116; every AXIsProcessTrusted() in main.swift; hint and CLI texts that name the Settings pane
- Trigger: 27.3, new install, first press; or the person adds Unwindow for chosen apps only.
- What the user sees: No prompt appears and the texts send the person to the wrong pane; with a partial grant status says accessibility yes while the yellow button only minimizes.
- Smallest fix: On 27.3+ open the pane itself, and check with the all-applications option, as alt-tab-macos SystemPermissions.swift does.
- How sure: One subagent, from web reports and alt-tab-macos source; the 27.3 behaviour was not checked a second time.
- Also in: unwindow

### 3. An app the person brings back is hidden again, up to about 20 s after the press

- Where: unwindow/main.swift:198-206, 257-270, 347-374; unwindow-cli/main.swift two lines lower
- Trigger: Finder has windows open; press the shortcut, then click an app in the Dock while Finder is still being minimized (0.8-1.5 s with Accessibility, 6-7 s by script, 20 s with the Automation prompt unanswered).
- What the user sees: The app comes up, then vanishes by itself.
- Smallest fix: From the end of the 0.25 s settle window collect the apps that were activated and leave them out of the last rehide.
- How sure: High: code alone, with the durations from its own comments. Found by four readings independently.
- Also in: unwindow

### 4. Split View is not taken out of full screen, and clear reports success

- Where: unwindow/main.swift:80-81; unwindow-cli/main.swift:82-83
- Trigger: Two apps in Split View, then a press or `unwindow-cli clear`.
- What the user sees: The Space stays; clear prints 0 full-screen windows found and 0 left and can exit 0.
- Smallest fix: Read pid and fs_wid from TileLayoutManager.TileSpaces as well, with exactly: conversions; test both exits sent together.
- How sure: High that a Space of this shape is skipped; the shape comes from a dump of com.apple.spaces.plist, not from the live call.
- Also in: unwindow

### 5. login on / login off quits the app and leaves it stopped when macOS refuses the change

- Where: holdq-cli/cli.swift:211-240; unwindow-cli/cli.swift:260-291
- Trigger: (a) `start`, then `login off` where it was never on: the status is then .notFound, not .notRegistered. (b) `login on` while running, and register() throws or ends in .requiresApproval.
- What the user sees: An error about Open at Login, exit 1, and the app is no longer running; nothing says so. ⌘Q quits at once again, or the shortcut is dead.
- Smallest fix: For off, act only on .enabled or .requiresApproval. Before each failure exit after the quit, open the app again if it was running.
- How sure: High for "a failure leaves it stopped" (code). The .notFound status and the throw rest on Apple documentation and a forum answer.
- Also in: holdq-cli

### 6. Approving Open at Login in System Settings while the app runs makes the two-copy overlap the code avoids elsewhere

- Where: holdq-cli/cli.swift:83-87; unwindow-cli/cli.swift:100-104
- Trigger: The login item is off in Settings, `start` runs an unwatched copy, then the person turns the item on.
- What the user sees: By the repo's own measurement the job copy then gets no Apple events: `login off` fails after 10 s, and a silent update downloads but cannot install.
- Smallest fix: In the job branch, if there were other copies: quit them, wait, then hand over with KickstartAfterExit and exit.
- How sure: Medium-high; that the switch in Settings starts the job at once was not measured.
- Also in: holdq-cli

### 7. Finder windows on another desktop stay, though the README says every Space

- Where: unwindow/main.swift:49, 324-327; unwindow-cli/main.swift:51, 326-329
- Trigger: A Finder window on Desktop 2, none on Desktop 1, press on Desktop 1.
- What the user sees: It stays; clear says "windows left: 0", exit 0.
- Smallest fix: With Accessibility press Minimize All even when Finder has nothing on this Space (one look on a Mac whether it reaches other Spaces), or state the limit.
- How sure: High that they are skipped (code).
- Also in: unwindow

### 8. shortcut can bind a numeric-keypad key

- Where: hotkey.swift:85, 109-111
- Trigger: `shortcut cmd++` or `cmd+*` on a US layout, `ctrl+opt+1` on French AZERTY.
- What the user sees: It prints the shortcut and exits 0, but the key is the keypad one; a MacBook has none.
- Smallest fix: Leave the keypad codes out of the search.
- How sure: High; worked through with hand-typed key tables, not on a Mac.
- Also in: no other repo

### 9. A setting may be lost, or the running app may keep the old one, while the new one is printed

- Where: cli.swift:235-243, 255-259
- Trigger: `shortcut` or `yellow-button` while Unwindow is not running (exit right after the write), or the app reads before the write arrives.
- What the user sees: The new value is printed, exit 0, the old one works.
- Smallest fix: CFPreferencesAppSynchronize after the writes, before asking the app and before exit.
- How sure: High that the step Apple's header asks for is missing; how often it matters is unknown.
- Also in: no other repo

### 10. Two update commands at once: the first waits 3 minutes and exits 1

- Where: updates.swift:58-71
- Trigger: A second `update` (or an agent's retry) while the first still runs.
- What the user sees: "No answer … in 3 minutes.", exit 1, although the check or the update succeeded.
- Smallest fix: Refuse the new id alone while an asked check is running, or keep a list of ids.
- How sure: High: code of both sides.
- Also in: holdq-cli

### 11. macOS 27: the first press after a late grant is cut off by Unwindow's own restart

- Where: unwindow/main.swift:391-392; unwindow-cli/main.swift:381-382; yellow.swift:61, 70-97
- Trigger: Accessibility given when the 10-minute watch is not running, then a press with Finder windows open.
- What the user sees: Finder's windows stay, once; the next press works.
- Smallest fix: Hold the restart until the press is done.
- How sure: Order of calls: high. That the answer comes within about 0.25 s: assumption.
- Also in: unwindow

### 12. The yellow button can stay dead after Accessibility is taken away and given again

- Where: yellow.swift:43, 61
- Trigger: Granted, revoked, granted again without quitting.
- What the user sees: A modifier-click only minimizes; the hint does not show; only a restart of Unwindow helps.
- Smallest fix: running should mean that the port is there, valid and enabled; the port = nil of the first finding.
- How sure: High that start() cannot repair it (code); that the old tap stays dead is an assumption.
- Also in: unwindow

### 13. Run by its full path, a mistyped command starts the app

- Where: unwindow/cli.swift:95-96; unwindow-cli/cli.swift:221-222
- Trigger: `…/MacOS/Unwindow stats` or any unknown word without dashes.
- What the user sees: A second copy starts and the command never returns; with the login job on, exit 0 as if it had worked.
- Smallest fix: HoldQ's test: also refuse words without a leading dash (holdq/cli.swift:94).
- How sure: High: code.
- Also in: unwindow

### 14. A version skipped in the windowed app stops the silent updates of the CLI edition

- Where: updates.swift:30-41
- Trigger: Skip This Version in the windowed app, later change to the CLI edition (same settings, own lower numbers).
- What the user sees: Daily updates stop until a higher version; nothing says so.
- Smallest fix: Remove Sparkle's three SUSkipped… keys before the updater starts.
- How sure: High: Sparkle 2.10.1 source. Few people will meet it.
- Also in: holdq-cli

### 15. After the app is moved, start hands over to a job that points at the old place

- Where: holdq-cli/cli.swift:82-91, 244; unwindow-cli/cli.swift:100-108, 295
- Trigger: Open at Login on, then `brew upgrade --greedy` or a manual move.
- What the user sees: "did not start", exit 1; only the SKILL files say to run `login on` again.
- Smallest fix: Check that the job runs after the kickstart, else open the bundle unwatched or say what to do.
- How sure: Medium: developer reports, not measured.
- Also in: holdq-cli

### 16. Cancelling the administrator prompt during update gives three silent minutes

- Where: updates.swift:134
- Trigger: The app is in a folder this user cannot write to; Cancel at the password prompt.
- What the user sees: "No answer … in 3 minutes.", exit 1.
- Smallest fix: Reply "error" from dismissUpdateInstallation when a reply is still owed.
- How sure: High: Sparkle source.
- Also in: holdq-cli

### 17. The default shortcut ⌃⌥Esc is also a VoiceOver command

- Where: unwindow/main.swift:432; unwindow-cli/hotkey.swift:17
- Trigger: VoiceOver on with its default modifier, press ⌃⌥Esc.
- What the user sees: VoiceOver may take the key.
- Smallest fix: Say so in the hint while VoiceOver is on; changing the default is the owner's choice.
- How sure: The keys collide by AppleVis's list; whether the hot key still fires was not tried.
- Also in: unwindow

### 18. A Finder window opened right after the press is minimized seconds later, with a needless Automation prompt

- Where: unwindow/main.swift:314-320, 336; unwindow-cli/main.swift:316-322, 338
- Trigger: Accessibility on, several Finder windows; press, then open a folder within about a second.
- What the user sees: After 4 s the script fallback runs and minimizes it.
- Smallest fix: Wait only for the windows that were there at the press.
- How sure: High for the path (code).
- Also in: unwindow

### 19. With the Minimize Button Off, a late grant is not seen until a relaunch (macOS 27.0-27.2)

- Where: yellow.swift:61, 109-113
- Trigger: Button Off, the prompt comes at a full-screen window and is allowed more than 10 minutes later.
- What the user sees: Full-screen windows stay until a restart of Unwindow.
- Smallest fix: Look for the grant in start() also when the modifiers are Off.
- How sure: High on the code; narrow case.
- Also in: unwindow

### 20. build keeps an old or half-copied Sparkle

- Where: unwindow/build:16, 22-28, 34; unwindow-cli/build:19, 25-31, 37
- Trigger: Raise the Sparkle version with vendor/ present, or interrupt the copy.
- What the user sees: The old or incomplete framework goes into the new build without a word; `lipo … && cp` hides a lipo failure.
- Smallest fix: holdq/build:20-30 and its lipo line.
- How sure: Certain: code. Not live, Sparkle has been 2.10.1 in every commit.
- Also in: unwindow

### 21. ß, Turkish ı and keypad Enter get a wrong name or key

- Where: unwindow-cli/hotkey.swift:59, 107; unwindow/window.swift:63
- Trigger: A shortcut on ß; `ctrl+opt+i` on Turkish Q; keypad Enter recorded in the window.
- What the user sees: "⌃⌥SS"; the ı key instead of i; "⌃⌥" with nothing after it.
- Smallest fix: Upper-case only when it can be lower-cased back; no control characters as names.
- How sure: High for ß and ı (Unicode mapping), medium for keypad Enter.
- Also in: unwindow

### 22. The self-restart shell takes sleep and kill from the inherited PATH

- Where: yellow.swift:90-97
- Trigger: Code already running as this user starts Unwindow with its own PATH before the grant.
- What the user sees: A foreign program may run as Unwindow's child, perhaps under its Accessibility grant.
- Smallest fix: Full paths and a clean environment, as unwindow-cli/cli.swift:91 has for the paths.
- How sure: The lookup was checked with bash on Linux; the grant passing on is an assumption. Low.
- Also in: unwindow

### 23. Windows of apps with no Dock icon stay and are not counted

- Where: unwindow/main.swift:45, 60, 172; unwindow-cli/main.swift:47, 62, 174
- Trigger: A settings window of a menu bar app is open, press.
- What the user sees: It stays; clear says "windows left: 0".
- Smallest fix: The owner's call: hide those too, or narrow "every window" in the README.
- How sure: High: code. May be intended.
- Also in: unwindow

### 24. The comment on update safety says more than Sparkle checks

- Where: updates.swift, header lines on the Developer ID signature
- Trigger: None for users today.
- What the user sees: Sparkle 2.10.1 compares the Developer ID team only when the EdDSA check fails, so the EdDSA key is the one secret that matters.
- Smallest fix: Correct the sentence.
- How sure: Certain: Sparkle/SUUpdateValidator.m:66-95, 172-227.
- Also in: unwindow, holdq, holdq-cli

## Weaker suspicions

- `clear` runs as an app with the same bundle id, so a parallel start, stop or status may count it.
- No answer in 5 s is printed as a shortcut that was set.
- `login on` when it is already on may fail with "already registered".
- VERSION and FEED left in the shell also go into a signed build.

## Suspected and refuted while reading

- Crash on any command-line argument: none found in a hand-worked table.
- Shortcut rollback with nothing stored before: works.
- The kickstart shell dying with the login job: own process group (corelibs source).

## Not read

- icon/src was only skimmed; it does not ship.
- Web pages that the fetch limit stopped, for example the pull requests on Split View detection and Thaw issue 1930.
