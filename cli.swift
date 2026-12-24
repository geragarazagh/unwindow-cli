// The command line of Unwindow's CLI edition, the only way to set it: there is no window. Run as unwindow-cli (a symlink
// to Unwindow.app/Contents/MacOS/Unwindow) or as Unwindow with a command:
//
//   unwindow-cli status [--json]          version, running, shortcut, yellow-button modifiers, Accessibility, Open at Login
//   unwindow-cli shortcut [KEYS]          prints or sets the shortcut (the window's Shortcut row)
//   unwindow-cli yellow-button [MODS|off] prints or sets the modifiers for a click on a yellow button (Minimize Button row)
//   unwindow-cli clear [--json]           hides every app now, as one press of the shortcut does
//   unwindow-cli login on|off             Open at Login (the window's switch)
//   unwindow-cli start | stop             start it in the background / quit it (the window's Quit)
//   unwindow-cli update                   check for an update now and install it silently (Check for Updates…)
//   unwindow-cli --version | --help
//
// status and clear answer as the windowed Unwindow's unwindow-cli does (github.com/geragarazagh/unwindow); status adds
// Accessibility, which the window showed as its hint «The yellow button needs Accessibility».
// The app itself is started with no command (double-click, `open`, the login agent) and just runs in the background.
// `clear` runs in the command's own process, so the Accessibility it needs for full-screen windows is the terminal's.

import AppKit
import Carbon.HIToolbox
import ServiceManagement

private let unwindowCliName = "unwindow-cli"

private let wmAppBundle: Bundle = {
    // executableURL, not argv[0]: run by name from PATH (the Homebrew symlink) argv[0] is the bare name, and the bundle
    // three levels above it is the current folder's, not the app's (measured 2026-11-23 in HoldQ: version 0, settings unread).
    let real = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath()
    let appURL = real.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return Bundle(url: appURL) ?? .main
}()

private var wmID: String { wmAppBundle.bundleIdentifier ?? "com.geragaraza.unwindow" }
private var wmVersion: String { wmAppBundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

// The app's own settings: run from inside the bundle they are .standard; a suite named after one's own id is refused.
private var wmDefaults: UserDefaults { wmID == Bundle.main.bundleIdentifier ? .standard : UserDefaults(suiteName: wmID) ?? .standard }

// Distributed notifications between unwindow-cli and the running app (updates.swift and main.swift answer them).
let wmUpdateRequest = Notification.Name("com.geragaraza.unwindow.cli.update")
let wmUpdateReply = Notification.Name("com.geragaraza.unwindow.cli.update.reply")
let wmStateRequest = Notification.Name("com.geragaraza.unwindow.cli.state")
let wmStateReply = Notification.Name("com.geragaraza.unwindow.cli.state.reply")

// The modifier sets the window offered for the yellow button, in its order (⌃⇧ the default; the ones with ⌥ last,
// because ⌥-click already minimises all of an app's windows; yellow.swift says why).
private let clickChoices: [Int] = [controlKey | shiftKey, controlKey | cmdKey, shiftKey | cmdKey, controlKey | shiftKey | cmdKey,
                                   controlKey, shiftKey, cmdKey, controlKey | optionKey, optionKey | shiftKey, optionKey | cmdKey]

// Open at Login is a launchd agent (Contents/Library/LaunchAgents/<id>.login.plist in the bundle) that runs this binary
// with --background and KeepAlive {Crashed = true}, Apple's standard way to keep a background app alive: launchd starts it
// again within seconds after a crash (SIGSEGV, SIGBUS, SIGILL, SIGABRT, SIGTRAP), and only then; a clean quit (`stop`,
// Sparkle's install), a Force Quit (SIGKILL) and a logout's SIGTERM leave it down (measured on HoldQ 2026-12-09).
// launchd watches only what it started itself, so while the job is registered
// the running copy must be the job's own:
// - a copy started any other way (`open`, a double-click, Sparkle's relaunch after an update) exits and has launchd start
//   the job once it is gone; `launchctl kickstart` without -k does nothing when the job already runs, so there is one copy
//   either way. Not while it still runs: a job copy started beside a LaunchServices copy never gets Apple events
//   (measured 2026-12-09: terminate() false, a quit event -600, so `stop` and `login off` could not quit it cleanly);
// - the job's copy quits any other copy still running (an unwatched one started before `login on`).
private var wmJobLabel: String { "\(wmID).login" }
var wmIsJob: Bool { ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == wmJobLabel }

// Asks launchd to start the login job (with restart: stop the running copy first and start it again); false when the
// job is not loaded (Open at Login off, waiting for approval, or launchd refused it), and the caller then runs or starts
// an unwatched copy, as with Open at Login off.
@discardableResult func wmKickstart(restart: Bool = false) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    p.arguments = ["kickstart"] + (restart ? ["-k"] : []) + ["gui/\(getuid())/\(wmJobLabel)"]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return false }
    p.waitUntilExit()
    return p.terminationStatus == 0
}

// The same, for a copy that is not the job's: a small shell waits for this process to end, then kickstarts the job, so
// the two copies never overlap (see above). False when the job is not loaded.
private func wmKickstartAfterExit() -> Bool {
    let target = "gui/\(getuid())/\(wmJobLabel)"
    let probe = Process()
    probe.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    probe.arguments = ["print", target]
    probe.standardOutput = FileHandle.nullDevice
    probe.standardError = FileHandle.nullDevice
    do { try probe.run() } catch { return false }
    probe.waitUntilExit()
    guard probe.terminationStatus == 0 else { return false }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.1; done; exec /bin/launchctl kickstart \"$2\"",
                   "sh", String(getpid()), target]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return false }
    return true
}

// Called when the binary runs as the app (no command): settles which copy runs, as above.
@MainActor func joinLoginJob() {
    if wmIsJob {
        let others = wmOthers()
        others.forEach { $0.terminate() }
        if !wmWait(5, { others.allSatisfy(\.isTerminated) }) { others.forEach { $0.forceTerminate() } }
    } else if wmLogin.status == .enabled, wmKickstartAfterExit() {
        exit(0)
    }
}

// True when the app was started as an app (Finder, Dock, launchd), not from a terminal or a script.
private func wmAnswersForItself() -> Bool {
    typealias Lookup = @convention(c) (pid_t) -> pid_t
    let me = getpid()
    if let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") {
        let r = unsafeBitCast(f, to: Lookup.self)(me)
        if r > 0 { return r == me }
    }
    return getppid() == 1
}

private func wmFail(_ s: String) -> Never {
    FileHandle.standardError.write(Data((s + "\n").utf8))
    exit(1)
}

private func wmJSON(_ obj: Any, exit code: Int32 = 0) -> Never {
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
          let text = String(data: data, encoding: .utf8) else { wmFail("Could not encode JSON.") }
    print(text)
    Foundation.exit(code)
}

private func wmOthers() -> [NSRunningApplication] {
    NSRunningApplication.runningApplications(withBundleIdentifier: wmID).filter { $0.processIdentifier != getpid() }
}

private func wmRunning() -> Bool { !wmOthers().isEmpty }

// `open -g`: started by LaunchServices like a double-click, so it is a normal app process, not a child of this one.
private func wmOpen() {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    p.arguments = ["-g", wmAppBundle.bundlePath, "--args", "--background"]
    try? p.run()
    p.waitUntilExit()
}

// Runs the main run loop until `done` or the time is up; true when done.
@MainActor private func wmWait(_ seconds: Double, _ done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if done() { return true }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }
    return done()
}

private var wmLogin: SMAppService { SMAppService.agent(plistName: "\(wmID).login.plist") }

private func wmClickTitle(_ m: Int) -> String { m == 0 ? "off" : modsTitle(m) }

// Asks the running app to read its settings again (`what`: reload, yellow) or only how things stand (state), and returns
// its answer: hotKey (the shortcut registered), accessibility, yellowButtonActive. Sent again every second until the
// answer, as `update` does (an app just started may not listen yet); nil when the app is not running or did not answer.
@MainActor private func wmAsk(_ what: String) -> [String: Bool]? {
    guard wmRunning() else { return nil }
    let center = DistributedNotificationCenter.default()
    let id = UUID().uuidString
    var answer: [String: Bool]?
    let token = center.addObserver(forName: wmStateReply, object: nil, queue: .main) { n in
        guard let info = n.userInfo, info["id"] as? String == id else { return }
        var a: [String: Bool] = [:]
        for k in ["hotKey", "accessibility", "yellowButtonActive"] { a[k] = info[k] as? Bool ?? false }
        MainActor.assumeIsolated { answer = a }
    }
    var sent = Date.distantPast
    _ = wmWait(5) {
        if answer == nil && Date().timeIntervalSince(sent) >= 1 {
            // Repeating it is harmless: reading the settings again is idempotent, and Accessibility is asked once in 10 s.
            center.postNotificationName(wmStateRequest, object: nil, userInfo: ["id": id, "what": what], deliverImmediately: true)
            sent = Date()
        }
        return answer != nil
    }
    center.removeObserver(token)
    return answer
}

private let accessibilityHint = "The yellow button needs Accessibility: System Settings > Privacy & Security > Accessibility, turn Unwindow on."

@MainActor func runUnwindowCLI(_ rawArgs: [String]) -> Bool {
    let exe = wmAppBundle.object(forInfoDictionaryKey: "CFBundleExecutable") as? String ?? "Unwindow"
    let named = URL(fileURLWithPath: rawArgs[0]).lastPathComponent != exe
    let rest = Array(rawArgs.dropFirst())
    let usage = """
    Usage: \(unwindowCliName) status [--json]           prints version, running state, shortcut, yellow-button
                                              modifiers, Accessibility and Open at Login
           \(unwindowCliName) shortcut [KEYS]           prints or sets the shortcut, e.g. ⌃⌥Esc, ctrl+opt+esc, cmd+shift+F5
           \(unwindowCliName) yellow-button [MODS|off]  prints or sets the keys to hold while clicking any window's
                                              yellow button: ⌃⇧ (default), ⌃⌘, ⇧⌘, ⌃⇧⌘, ⌃, ⇧, ⌘, ⌃⌥, ⌥⇧, ⌥⌘
           \(unwindowCliName) clear [--json]            hides every app now, as the shortcut does, and prints what it did
           \(unwindowCliName) login on|off              turns Open at Login on or off
           \(unwindowCliName) start | stop              starts Unwindow in the background / quits it
           \(unwindowCliName) update                    checks for an update now and installs it silently
           \(unwindowCliName) --version | --help
    """
    let guiFlags: Set<String> = ["--login", "--background"]
    guard let cmd = rest.first else {
        if named || isatty(STDIN_FILENO) != 0 { print(usage); exit(0) }   // the binary of a downloaded image, run in a terminal: no app starts there
        return false
    }
    let tail = Array(rest.dropFirst())
    switch cmd {
    case "--help", "-h":
        print(usage); exit(0)
    case "--version", "-V":
        print("Unwindow \(wmVersion)"); exit(0)
    case "status", "shortcut", "yellow-button", "clear", "login", "start", "stop", "update":
        break
    default:
        // A single dash passes: AppKit takes such arguments (-AppleLanguages …).
        if named || !cmd.hasPrefix("-") || (cmd.hasPrefix("--") && !guiFlags.contains(cmd)) { wmFail(usage) }
        return false
    }
    if wmAnswersForItself() {
        wmFail("\(unwindowCliName) runs from a terminal or script, not launched as an app or launchd job.")
    }
    switch cmd {
    case "shortcut":
        guard tail.count <= 1 else { wmFail(usage) }
        let d = wmDefaults
        guard let text = tail.first else { print(shortcutTitle(loadShortcut(from: d))); exit(0) }
        guard let new = parseShortcut(text) else { wmFail("Not a shortcut: \(text). Examples: ⌃⌥Esc, ctrl+opt+esc, cmd+shift+F5.") }
        if let problem = shortcutProblem(new) { wmFail("\(shortcutTitle(new)): \(problem).") }
        let old = (d.object(forKey: "key"), d.object(forKey: "mods"))
        d.set(new.key, forKey: "key")   // nosemgrep (a shortcut key code in the app's own defaults, not a secret)
        d.set(new.mods, forKey: "mods")
        let answer = wmAsk("reload")
        if let a = answer, a["hotKey"] != true {
            // The window kept the old shortcut when the new one could not be registered; so does the command.
            d.set(old.0, forKey: "key"); d.set(old.1, forKey: "mods")
            _ = wmAsk("reload")
            wmFail("\(shortcutTitle(new)): This shortcut can’t be used.")
        }
        print("shortcut: \(shortcutTitle(new))")
        if answer == nil {
            FileHandle.standardError.write(Data((wmRunning() ? "Saved, but Unwindow did not answer: \(unwindowCliName) stop, then start.\n"
                                                 : "Saved; Unwindow is not running: \(unwindowCliName) start\n").utf8))
        }
        exit(0)
    case "yellow-button":
        guard tail.count <= 1 else { wmFail(usage) }
        let d = wmDefaults
        guard let text = tail.first else { print(wmClickTitle(YellowButton.loadMods(from: d))); exit(0) }
        let m: Int
        if text.lowercased() == "off" { m = 0 } else {
            guard let (mods, rest) = parseMods(text), rest.isEmpty, clickChoices.contains(mods) else {
                wmFail("Not one of the choices: \(text). Choices: ⌃⇧ (default), ⌃⌘, ⇧⌘, ⌃⇧⌘, ⌃, ⇧, ⌘, ⌃⌥, ⌥⇧, ⌥⌘, off.")
            }
            m = mods
        }
        d.set(m, forKey: "clickMods")
        let a = wmAsk("yellow")
        print("yellowButton: \(wmClickTitle(m))")
        if a == nil {
            FileHandle.standardError.write(Data((wmRunning() ? "Saved, but Unwindow did not answer: \(unwindowCliName) stop, then start.\n"
                                                 : "Saved; Unwindow is not running: \(unwindowCliName) start\n").utf8))
        }
        if m != 0, let a, a["accessibility"] != true { FileHandle.standardError.write(Data((accessibilityHint + "\n").utf8)) }
        exit(0)
    case "login":
        guard tail.count == 1, let on = ["on": true, "off": false][tail[0]] else { wmFail(usage) }
        let wasRunning = wmRunning()
        do {
            if on {
                if wmLogin.status == .requiresApproval {
                    wmFail("Open at Login waits for approval: System Settings > General > Login Items & Extensions, turn Unwindow on.")
                }
                // The job starts its own copy at once (RunAtLoad). A copy already running is quit first so the two never
                // overlap: after an overlap LaunchServices answered every later `open` with error -600 (measured on
                // HoldQ 2026-12-09). Already on: nothing is quit, the job's copy is the running one.
                if wmLogin.status != .enabled && wmRunning() {
                    wmOthers().forEach { $0.terminate() }
                    guard wmWait(10, { !wmRunning() }) else { wmFail("\("Unwindow") did not quit; Open at Login left off.") }
                }
                try wmLogin.register()
            } else if wmLogin.status == .enabled || wmLogin.status == .requiresApproval {
                // Removing the job makes launchd kill the copy it runs at once, by signal, with no quit path (measured on
                // HoldQ 2026-12-09). Open at Login off asks for no quit, so a running copy is quit cleanly first, as
                // `stop` does, and started again after, unwatched as any start with Open at Login off.
                if wasRunning {
                    wmOthers().forEach { $0.terminate() }
                    guard wmWait(10, { !wmRunning() }) else { wmFail("\("Unwindow") did not quit; Open at Login left on.") }
                }
                try wmLogin.unregister()
                if wasRunning { wmOpen() }
            }
        } catch {
            if wasRunning && !wmRunning() { wmOpen() }   // quit above for the change that did not come
            wmFail("Open at Login could not be turned \(on ? "on" : "off"): \(error.localizedDescription)")
        }
        let now = wmLogin.status == .enabled
        if on && wmLogin.status == .requiresApproval {
            if wasRunning && !wmRunning() { wmOpen() }
            wmFail("Open at Login waits for approval: System Settings > General > Login Items & Extensions, turn Unwindow on.")
        }
        guard now == on else { wmFail("Open at Login is still \(now ? "on" : "off").") }
        print("openAtLogin: \(on ? "yes" : "no")"); exit(0)
    case "start":
        guard tail.isEmpty else { wmFail(usage) }
        if !wmRunning() && !(wmLogin.status == .enabled && wmKickstart()) { wmOpen() }
        guard wmWait(10, wmRunning) else { wmFail("Unwindow did not start." + (wmLogin.status == .enabled ? " Its login job may be stuck: \(unwindowCliName) login off, then login on." : "")) }
        print("running: yes")
        // There is no window to show them: the keys to press, and what is still missing.
        print("shortcut: \(shortcutTitle(loadShortcut(from: wmDefaults)))")
        print("openAtLogin: \(wmLogin.status == .enabled ? "yes" : "no")")
        if let a = wmAsk("state") {
            if a["accessibility"] != true {
                let hint = YellowButton.loadMods(from: wmDefaults) == 0 ? accessibilityHint.replacingOccurrences(of: "The yellow button needs", with: "Full-screen windows need") : accessibilityHint
                FileHandle.standardError.write(Data((hint + "\n").utf8))
            }
            if a["hotKey"] != true { wmFail("The shortcut can’t be used: set another with \(unwindowCliName) shortcut KEYS.") }
        }
        exit(0)
    case "stop":
        guard tail.isEmpty else { wmFail(usage) }
        wmOthers().forEach { $0.terminate() }
        if !wmWait(5, { !wmRunning() }) { wmOthers().forEach { $0.forceTerminate() } }
        guard wmWait(5, { !wmRunning() }) else { wmFail("Unwindow did not quit.") }
        print("running: no"); exit(0)
    case "update":
        guard tail.isEmpty else { wmFail(usage) }
        wmUpdate()
    case "clear":
        let json = tail == ["--json"]
        guard tail.isEmpty || json else { wmFail(usage) }
        wmClear(json)
    default:
        break
    }
    let json = tail == ["--json"]
    guard tail.isEmpty || json else { wmFail(usage) }
    let d = wmDefaults
    let running = wmRunning()
    let shortcut = shortcutTitle(loadShortcut(from: d))
    let click = wmClickTitle(YellowButton.loadMods(from: d))
    let login = wmLogin.status == .enabled
    // Only the running app can tell: Accessibility is its own grant, and the keys and the click are held by it.
    let state = wmAsk("state")
    let accessibility = state?["accessibility"], hears = state?["hotKey"], button = click == "off" ? false : state?["yellowButtonActive"]
    if json {
        wmJSON(["version": wmVersion, "running": running, "shortcut": shortcut, "yellowButton": click,
                "accessibility": accessibility.map { $0 as Any } ?? NSNull(), "openAtLogin": login,
                "shortcutActive": hears.map { $0 as Any } ?? NSNull(), "yellowButtonActive": button.map { $0 as Any } ?? NSNull()])
    }
    print("version: \(wmVersion)")
    print("running: \(running ? "yes" : "no")")
    print("shortcut: \(shortcut)\(hears == false ? " (macOS refused it: set another)" : "")")
    print("yellowButton: \(click)\(button == false && click != "off" ? " (not heard: it needs Accessibility)" : "")")
    print("accessibility: \(accessibility.map { $0 ? "yes" : "no" } ?? (running ? "unknown (Unwindow did not answer)" : "unknown (not running)"))")
    print("openAtLogin: \(login ? "yes" : "no")")
    exit(0)
}

// clear: the same code as a press, then a look at what is left on screen.
@MainActor private func wmClear(_ json: Bool) -> Never {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    onMain {
        Clear.run(prompt: false) { r in
            // Hiding is asynchronous on the window server's side: the count is taken a moment later, off the main
            // thread (both lists wait for the window server).
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.5) {
                let left = visibleWindowCount(), fsLeft = FullScreen.windows().values.reduce(0) { $0 + $1.count }
                if json {
                    wmJSON(["hiddenApps": r.hiddenApps, "fullScreenWindows": r.fullScreenWindows, "leftFullScreen": r.leftFullScreen,
                            "finderWindows": r.finderWindows, "accessibility": r.accessibility, "milliseconds": r.milliseconds,
                            "windowsLeft": left, "fullScreenWindowsLeft": fsLeft], exit: left == 0 && fsLeft == 0 ? 0 : 1)
                }
                print("hidden apps: \(r.hiddenApps)")
                print("full-screen windows: \(r.fullScreenWindows), taken out: \(r.leftFullScreen)\(r.accessibility ? "" : " (no Accessibility)")")
                print("Finder windows minimized: \(r.finderWindows ? "yes" : "no")")
                print("time: \(r.milliseconds) ms")
                print("windows left: \(left), full-screen windows left: \(fsLeft)")
                exit(left == 0 && fsLeft == 0 ? 0 : 1)
            }
        }
    }
    app.run()
    exit(1)
}

// The running app owns its updater (one Sparkle per app, and the install replaces the bundle it runs from), so the
// check is asked of it; its replies are printed as they come. An installed update restarts Unwindow by itself.
@MainActor private func wmUpdate() -> Never {
    guard wmRunning() else { wmFail("Unwindow is not running; start it first: \(unwindowCliName) start") }
    let before = wmVersion
    let center = DistributedNotificationCenter.default()
    var finished = false, heard = false, failed = false, installing: String?
    let request = ["id": UUID().uuidString]
    let token = center.addObserver(forName: wmUpdateReply, object: nil, queue: .main) { n in
        guard n.userInfo?["id"] as? String == request["id"] else { return }   // another command's replies
        let text = n.userInfo?["message"] as? String ?? ""
        let state = n.userInfo?["state"] as? String ?? ""
        MainActor.assumeIsolated {
            print(text)
            heard = true
            if state == "installing" { installing = n.userInfo?["version"] as? String }
            if state == "error" { failed = true }
            if state != "progress" { finished = true }
        }
    }
    // Sent again every second until the first reply: an app just started may not listen yet (measured 2026-12-09 in
    // HoldQ: a request right after `start` was lost). The id makes the repeats one request for the app, and
    // the app answers only a request that carries one.
    var sent = Date.distantPast
    let answered = wmWait(180) {
        if !heard && Date().timeIntervalSince(sent) >= 1 {
            center.postNotificationName(wmUpdateRequest, object: nil, userInfo: request, deliverImmediately: true)
            sent = Date()
        }
        return finished
    }
    center.removeObserver(token)
    guard answered else { wmFail("No answer from Unwindow in 3 minutes.") }
    if failed { exit(1) }
    guard let installing else { exit(0) }
    // The bundle on disk carries the new version and a new process runs from it.
    let plist = wmAppBundle.bundleURL.appendingPathComponent("Contents/Info.plist")
    let updated = wmWait(120) {
        let v = (NSDictionary(contentsOf: plist)?["CFBundleShortVersionString"] as? String) ?? before
        return v != before && wmRunning()
    }
    guard updated else { wmFail("The update to \(installing) did not finish in 2 minutes.") }
    print("Updated to \(installing); running.")
    exit(0)
}
