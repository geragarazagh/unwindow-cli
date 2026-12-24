// The shortcut: what the windowed Unwindow's window.swift does for its hot key, with the window cut out. Setting it is
// `unwindow-cli shortcut` (cli.swift); the running app re-reads it when told (main.swift, `App.reload`).
//
// - The hot key is a Carbon RegisterEventHotKey: it needs no Accessibility permission. It is stored as a virtual key
//   code, a physical key, so it works in every keyboard layout.
// - macOS does not report a key held by another app (RegisterEventHotKey answered noErr with the key already taken) and
//   acts on its own keys before an app hears them, so only macOS's own list is checked (`takenByMacOS`), as the window did.

import AppKit
import Carbon.HIToolbox

struct Shortcut: Equatable {
    var key: Int    // virtual key code
    var mods: Int   // Carbon modifiers: cmdKey, optionKey, controlKey, shiftKey
}

let defaultShortcut = Shortcut(key: kVK_Escape, mods: controlKey | optionKey)

let functionKeys: [Int: String] = [
    kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
    kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14",
    kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20"]

let namedKeys: [Int: String] = [
    kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘",
    kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ForwardDelete: "⌦", kVK_Delete: "⌫", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Escape: "Esc",
    kVK_ANSI_KeypadEnter: "⌤", kVK_ANSI_KeypadClear: "⌧", kVK_Help: "Help"]

let shortcutModifierMask = cmdKey | optionKey | controlKey | shiftKey

func defaultsInt(_ d: UserDefaults, _ key: String) -> Int? {
    guard let obj = d.object(forKey: key) else { return nil }
    if let n = obj as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return Int(exactly: n) }
    if let s = obj as? String { return Int(s) }
    return nil
}

// A stored value that is out of range or would type a plain letter falls back to the default (0.2's hardening).
func loadShortcut(from d: UserDefaults = .standard) -> Shortcut {
    guard d.object(forKey: "key") != nil else { return defaultShortcut }
    guard let key = defaultsInt(d, "key"), (0...0x7F).contains(key) else { return defaultShortcut }
    let mods = d.object(forKey: "mods") == nil ? 0 : (defaultsInt(d, "mods") ?? -1)
    guard mods >= 0, (mods & ~shortcutModifierMask) == 0 else { return defaultShortcut }
    guard mods & (cmdKey | optionKey | controlKey) != 0 || functionKeys[key] != nil else { return defaultShortcut }
    return Shortcut(key: key, mods: mods)
}

private func asciiLayout() -> UnsafePointer<UCKeyboardLayout>? {
    guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
          let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
    let data = unsafeBitCast(raw, to: CFData.self)
    return unsafeBitCast(CFDataGetBytePtr(data), to: UnsafePointer<UCKeyboardLayout>.self)
}

private func typed(_ layout: UnsafePointer<UCKeyboardLayout>, _ vk: UInt16) -> String? {
    var dead: UInt32 = 0, count = 0
    var chars = [UniChar](repeating: 0, count: 4)
    guard UCKeyTranslate(layout, vk, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                         OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &count, &chars) == noErr, count > 0 else { return nil }
    // Keypad Enter and its like give control characters; ß in capitals would be two letters.
    let c = String(utf16CodeUnits: chars, count: count), up = c.uppercased()
    if c.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) { return nil }
    return up.count == c.count && up.lowercased() == c ? up : c
}

// The Latin character of a key, whatever layout is on: a shortcut reads ⌘K, not ⌘Л.
func keyName(_ key: Int) -> String {
    if let name = functionKeys[key] ?? namedKeys[key] { return name }
    guard (0...0x7F).contains(key), let vk = UInt16(exactly: key), let layout = asciiLayout() else { return "?" }
    return typed(layout, vk) ?? "?"
}

func modsTitle(_ m: Int) -> String {
    (m & controlKey != 0 ? "⌃" : "") + (m & optionKey != 0 ? "⌥" : "") + (m & shiftKey != 0 ? "⇧" : "") + (m & cmdKey != 0 ? "⌘" : "")
}

func shortcutTitle(_ s: Shortcut) -> String { modsTitle(s.mods) + keyName(s.key) }

// Modifiers written as symbols (⌃⌥⇧⌘) or words joined by + or - (ctrl+option, control-shift); nil if a part is unknown.
// The rest after the modifiers, if any, is returned as the key.
func parseMods(_ text: String) -> (mods: Int, rest: String)? {
    let words: [String: Int] = ["ctrl": controlKey, "control": controlKey, "⌃": controlKey, "^": controlKey,
                                "opt": optionKey, "option": optionKey, "alt": optionKey, "⌥": optionKey,
                                "shift": shiftKey, "⇧": shiftKey, "cmd": cmdKey, "command": cmdKey, "⌘": cmdKey]
    var mods = 0
    var s = Substring(text)
    while let c = s.first, let m = words[String(c)] { mods |= m; s = s.dropFirst() }
    var parts = s.split(whereSeparator: { $0 == "+" || $0 == "-" }).map { String($0) }
    if s.hasSuffix("+") || s.hasSuffix("-") { parts.append(String(s.last!)) }   // ⌃⌥- : the minus key itself
    var rest = ""
    for (i, p) in parts.enumerated() {
        if let m = words[p.lowercased()] { mods |= m; continue }
        guard i == parts.count - 1 else { return nil }
        rest = p
    }
    return (mods, rest)
}

// «⌃⌥Esc», «ctrl+opt+esc», «cmd-shift-k», «F5»: the shortcut a person types, back to a key code and modifiers.
func parseShortcut(_ text: String) -> Shortcut? {
    guard let (mods, rest) = parseMods(text), !rest.isEmpty else { return nil }
    let aliases: [String: Int] = ["esc": kVK_Escape, "escape": kVK_Escape, "space": kVK_Space, "return": kVK_Return,
        "enter": kVK_Return, "tab": kVK_Tab, "delete": kVK_Delete, "backspace": kVK_Delete, "forwarddelete": kVK_ForwardDelete,
        "left": kVK_LeftArrow, "right": kVK_RightArrow, "up": kVK_UpArrow, "down": kVK_DownArrow, "home": kVK_Home,
        "end": kVK_End, "pageup": kVK_PageUp, "pagedown": kVK_PageDown]
    let low = rest.lowercased()
    if let k = aliases[low] { return Shortcut(key: k, mods: mods) }
    if let k = functionKeys.first(where: { $0.value.lowercased() == low })?.key { return Shortcut(key: k, mods: mods) }
    if let k = namedKeys.first(where: { $0.value == rest })?.key { return Shortcut(key: k, mods: mods) }
    guard rest.count == 1, let layout = asciiLayout() else { return nil }
    let up = rest.uppercased(), want = up.count == rest.count && up.lowercased() == rest.lowercased() ? up : rest
    // The key that types this character in the ASCII-capable layout, as keyName shows it.
    for vk in 0...0x7F where functionKeys[vk] == nil && namedKeys[vk] == nil {
        if typed(layout, UInt16(vk)) == want { return Shortcut(key: vk, mods: mods) }
    }
    return nil
}

// Keys macOS lists as its own. Most never reach the app; the ones that do are named as a conflict.
func takenByMacOS(_ s: Shortcut) -> Bool {
    var list: Unmanaged<CFArray>?
    guard CopySymbolicHotKeys(&list) == noErr, let all = list?.takeRetainedValue() as? [[String: Any]] else { return false }
    return all.contains {
        ($0[kHISymbolicHotKeyEnabled] as? Bool) == true && ($0[kHISymbolicHotKeyCode] as? Int) == s.key
            && (($0[kHISymbolicHotKeyModifiers] as? Int) ?? -1) & shortcutModifierMask == s.mods
    }
}

// Shortcuts every app has: taken, they would clear the screen where a copy or a quit was meant.
// With one modifier alone nearly every key is somebody's (⌘R, ⌘←, ⌃C in a terminal, ⌥2 a character), but for the function keys.
func usedByApps(_ s: Shortcut) -> Bool {
    if [cmdKey, optionKey, controlKey].contains(s.mods) && functionKeys[s.key] == nil { return true }
    guard s.mods == cmdKey || s.mods == cmdKey | shiftKey else { return false }
    return s.key == kVK_Return || "CVXZASQWNOPFTHM,`".contains(keyName(s.key))   // by the letter in the Latin layout, as on Dvorak or AZERTY
}

// Why a shortcut can't be set, in the window's own words; nil when it can.
func shortcutProblem(_ s: Shortcut) -> String? {
    // A plain letter or Shift + letter would stop typing that letter everywhere. F-keys type nothing.
    if s.mods & (cmdKey | optionKey | controlKey) == 0 && functionKeys[s.key] == nil { return "Needs ⌘, ⌥ or ⌃" }
    if usedByApps(s) { return "Apps use this shortcut" }
    if takenByMacOS(s) { return "Conflicts with macOS" }
    return nil
}

// Carbon's handler is a C function and can capture nothing.
private var onHotKey: (() -> Void)?

@MainActor enum HotKey {
    private static var ref: EventHotKeyRef?
    private static var installed = false
    static var registered: Bool { ref != nil }

    static func register(_ s: Shortcut, action: @escaping () -> Void) -> OSStatus {
        onHotKey = action
        if !installed {
            installed = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                onMain { onHotKey?() }
                return noErr
            }, 1, &spec, nil, nil)
        }
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        guard (0...0x7F).contains(s.key), s.mods >= 0, (s.mods & ~shortcutModifierMask) == 0,
              let vk = UInt32(exactly: s.key), let vm = UInt32(exactly: s.mods) else { return OSStatus(paramErr) }
        let id = EventHotKeyID(signature: OSType(0x4B45_5931), id: 1)
        return RegisterEventHotKey(vk, vm, id, GetApplicationEventTarget(), 0, &ref)
    }
}
