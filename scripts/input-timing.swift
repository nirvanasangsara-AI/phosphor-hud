// Repeated hardware-style input against a running packaged Phosphor.
// Build: swiftc -O scripts/input-timing.swift -o /tmp/input-timing
// Usage: input-timing rclick <pid> <zone: header|body|row|footer> <hold-ms> <count> [switch]
//        input-timing type <pid> <dialog-menu-title> <text> <count> [korean]
// Prints one summary line: "<label> opened=a/n stayed=b/n ..."
import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation

typealias Window = [String: Any]
let args = CommandLine.arguments
let source = CGEventSource(stateID: .hidSystemState)
source?.localEventsSuppressionInterval = 0

func pause(_ s: Double) { Thread.sleep(forTimeInterval: s) }
func windows(_ pid: pid_t) -> [Window] {
    (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [Window] ?? [])
        .filter { $0[kCGWindowOwnerPID as String] as? pid_t == pid }
}
func layer(_ w: Window) -> Int { w[kCGWindowLayer as String] as? Int ?? 0 }
func bounds(_ w: Window) -> CGRect? {
    guard let d = w[kCGWindowBounds as String] as? NSDictionary else { return nil }
    return CGRect(dictionaryRepresentation: d)
}
let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
func menuOpen(_ pid: pid_t) -> Bool {
    windows(pid).contains { w in
        guard let b = bounds(w) else { return false }
        return layer(w) >= menuLevel && b.width >= 40 && b.height >= 20
    }
}
func mouse(_ type: CGEventType, _ at: CGPoint, button: CGMouseButton = .right) {
    CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: at, mouseButton: button)?
        .post(tap: .cghidEventTap)
}
func key(_ code: CGKeyCode, flags: CGEventFlags = []) {
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
        e?.flags = flags
        e?.post(tap: .cghidEventTap)
        pause(0.012)
    }
}
func hud(_ pid: pid_t) -> CGRect {
    guard let r = windows(pid).filter({ layer($0) == 3 }).compactMap(bounds).max(by: { $0.height < $1.height }) else {
        fatalError("no floating HUD window for pid \(pid)")
    }
    return r
}
func front(_ bundle: String) -> Bool {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { return false }
    app.activate()
    let until = Date().addingTimeInterval(1.0)
    while Date() < until {
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundle { return true }
        pause(0.005)
    }
    return false
}
func closeMenu(_ pid: pid_t) {
    var tries = 0
    while menuOpen(pid) && tries < 6 { key(53); pause(0.12); tries += 1 }
}

func rclick() {
    let pid = pid_t(args[2])!
    let zone = args[3]
    let hold = Double(args[4])! / 1000
    let count = Int(args[5])!
    let switchFirst = args.count > 6 && args[6] == "switch"
    let r = hud(pid)
    let point: CGPoint
    switch zone {
    case "header": point = CGPoint(x: r.midX, y: r.minY + 12)
    case "footer": point = CGPoint(x: r.midX, y: r.maxY - 14)
    case "row": point = CGPoint(x: r.midX, y: r.minY + min(r.height * 0.3, 90))
    case "body": point = CGPoint(x: r.midX, y: r.midY)
    default:
        // "dx,dy": offset from the HUD's top-left corner in points.
        let p = zone.split(separator: ",").compactMap { Double($0) }
        point = CGPoint(x: r.minX + p[0], y: r.minY + p[1])
    }
    var opened = 0, stayed = 0, late = 0
    var missOpen: [Int] = [], missStay: [Int] = []
    for i in 1...count {
        closeMenu(pid)
        if switchFirst {
            mouse(.mouseMoved, point, button: .left)
            pause(0.05)
            _ = front("com.apple.finder")
            pause(0.03)
        } else {
            mouse(.mouseMoved, CGPoint(x: point.x + 1, y: point.y), button: .left)
            pause(0.05)
            mouse(.mouseMoved, point, button: .left)
            pause(0.08)
        }
        mouse(.rightMouseDown, point)
        var sawOpen = false
        let until = Date().addingTimeInterval(hold)
        while Date() < until { if menuOpen(pid) { sawOpen = true }; pause(0.005) }
        mouse(.rightMouseUp, point)
        // A menu that opens up to 300ms after the release still counts as opened.
        let lateUntil = Date().addingTimeInterval(0.3)
        while !sawOpen && Date() < lateUntil { if menuOpen(pid) { sawOpen = true; late += 1 }; pause(0.005) }
        // Still up 1s after the button came up, sampled throughout.
        var stays = sawOpen
        let stayUntil = Date().addingTimeInterval(1.0)
        while Date() < stayUntil { if !menuOpen(pid) { stays = false }; pause(0.01) }
        if sawOpen { opened += 1 } else { missOpen.append(i) }
        if stays { stayed += 1 } else { missStay.append(i) }
        closeMenu(pid)
        pause(0.15)
    }
    print("rclick zone=\(zone) hold=\(Int(hold * 1000))ms switch=\(switchFirst ? 1 : 0) opened=\(opened)/\(count) stayed=\(stayed)/\(count) late=\(late) missOpen=\(missOpen) missStay=\(missStay)")
}

/// Selection still works: a press-drag-release onto an item, or a release and then a left click on an item.
/// Passes when the menu closes after the item is chosen.
func pick() {
    let pid = pid_t(args[2])!
    let hold = Double(args[4])! / 1000
    let count = Int(args[5])!
    let how = args[6]
    let r = hud(pid)
    let p = args[3].split(separator: ",").compactMap { Double($0) }
    let point = CGPoint(x: r.minX + p[0], y: r.minY + p[1])
    let item = CGPoint(x: point.x + 50, y: point.y + (args.count > 7 ? Double(args[7])! : 38))
    var chose = 0
    for _ in 1...count {
        closeMenu(pid)
        mouse(.mouseMoved, point, button: .left); pause(0.1)
        mouse(.rightMouseDown, point)
        pause(hold)
        if how == "drag" {
            for i in 1...8 {
                let t = Double(i) / 8
                mouse(.rightMouseDragged, CGPoint(x: point.x + (item.x - point.x) * t, y: point.y + (item.y - point.y) * t))
                pause(0.03)
            }
            pause(0.15)
            mouse(.rightMouseUp, item)
        } else {
            mouse(.rightMouseUp, point)
            pause(0.3)
            for i in 1...8 {
                let t = Double(i) / 8
                mouse(.mouseMoved, CGPoint(x: point.x + (item.x - point.x) * t, y: point.y + (item.y - point.y) * t), button: .left)
                pause(0.03)
            }
            pause(0.15)
            mouse(.leftMouseDown, item, button: .left); pause(0.06); mouse(.leftMouseUp, item, button: .left)
        }
        let until = Date().addingTimeInterval(0.8)
        var closed = false
        while Date() < until { if !menuOpen(pid) { closed = true; break }; pause(0.01) }
        if closed { chose += 1 }
        pause(0.4)
        closeMenu(pid)
    }
    print("pick zone=\(args[3]) hold=\(Int(hold * 1000))ms how=\(how) chose=\(chose)/\(count)")
}

// Keycodes for the ANSI letters, enough for ASCII words.
let keycodes: [Character: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
    "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38,
    "k": 40, "n": 45, "m": 46,
]

func inputSource(_ id: String) -> TISInputSource? {
    let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
    return (TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource])?.first
}

func currentInput() -> String {
    let cur = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
    return Unmanaged<CFString>.fromOpaque(TISGetInputSourceProperty(cur, kTISPropertyInputSourceID)).takeUnretainedValue() as String
}

/// The Korean mode only selects once its parent input method is enabled.
func selectInput(_ id: String) -> Bool {
    if currentInput() == id { return true }
    if id.hasPrefix("com.apple.inputmethod.Korean"), let parent = inputSource("com.apple.inputmethod.Korean") {
        TISEnableInputSource(parent)
    }
    guard let src = inputSource(id) else { return false }
    TISEnableInputSource(src)
    for _ in 0..<20 {
        if TISSelectInputSource(src) == noErr, currentInput() == id { return true }
        pause(0.1)
    }
    return false
}

// MARK: dialogs

func ax(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, n as CFString, &v); return v }
func axKids(_ e: AXUIElement) -> [AXUIElement] { ax(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
func axTitle(_ e: AXUIElement) -> String { ax(e, kAXTitleAttribute) as? String ?? "" }
func axRole(_ e: AXUIElement) -> String { ax(e, kAXRoleAttribute) as? String ?? "" }

/// Presses a status-item menu path such as "Activity/Reset feed URL…" through accessibility.
func pressMenu(_ pid: pid_t, _ path: [String]) -> Bool {
    guard let extras = ax(AXUIElementCreateApplication(pid), "AXExtrasMenuBar"),
          var cur = axKids(extras as! AXUIElement).first else { return false }
    for want in path {
        guard let menu = axKids(cur).first,
              let hit = axKids(menu).first(where: { axTitle($0).hasPrefix(want) }) else { return false }
        cur = hit
    }
    return AXUIElementPerformAction(cur, kAXPressAction as CFString) == .success
}

func dialogWindows(_ pid: pid_t) -> Set<Int> {
    Set(windows(pid).filter { layer($0) == Int(CGWindowLevelForKey(.statusWindow)) || layer($0) == Int(CGWindowLevelForKey(.modalPanelWindow)) }
        .compactMap { $0[kCGWindowNumber as String] as? Int })
}

/// Text in every editable field of the front dialog, joined with "|".
func dialogText(_ pid: pid_t) -> String {
    let app = AXUIElementCreateApplication(pid)
    var out: [String] = []
    func walk(_ e: AXUIElement, _ d: Int) {
        let role = axRole(e)
        if role == "AXTextField" || role == "AXTextArea" { out.append(ax(e, kAXValueAttribute) as? String ?? "") }
        if d < 12 { for k in axKids(e) { walk(k, d + 1) } }
    }
    for w in axKids(app) where axRole(w) == "AXWindow" {
        let sub = ax(w, kAXSubroleAttribute) as? String ?? ""
        if sub == "AXDialog" || sub == "AXSystemDialog" || axKids(w).contains(where: { axRole($0) == "AXButton" }) { walk(w, 0) }
    }
    return out.joined(separator: "|")
}

/// type <pid> <menu/path> <letters> <expect> <count> [ko] [return|escape]
/// Opens the dialog, types as soon as the window is on screen, then reads the fields back.
func typeDialog() {
    let pid = pid_t(args[2])!
    let path = args[3].split(separator: "/").map(String.init)
    let letters = args[4]
    let expect = args[5]
    let count = Int(args[6])!
    let korean = args.count > 7 && args[7] == "ko"
    let dismiss = args.count > 8 ? args[8] : "escape"
    var got = 0, closed = 0
    var seen: [String] = []
    for _ in 1...count {
        guard selectInput(korean ? "com.apple.inputmethod.Korean.2SetKorean" : "com.apple.keylayout.ABC") else {
            print("input source did not select"); exit(3)
        }
        pause(0.2)
        let before = dialogWindows(pid)
        guard pressMenu(pid, path) else { print("menu path not found: \(args[3])"); exit(2) }
        let until = Date().addingTimeInterval(3)
        while Date() < until && dialogWindows(pid).subtracting(before).isEmpty { pause(0.002) }
        for ch in letters { if let c = keycodes[ch] { key(c); pause(0.02) } }
        pause(0.35)
        let text = dialogText(pid)
        seen.append(text)
        if text.split(separator: "|", omittingEmptySubsequences: false).contains(where: { $0.contains(expect) }) { got += 1 }
        key(dismiss == "return" ? 36 : 53)
        let gone = Date().addingTimeInterval(1.5)
        while Date() < gone && !dialogWindows(pid).subtracting(before).isEmpty { pause(0.01) }
        if dialogWindows(pid).subtracting(before).isEmpty { closed += 1 } else { key(53); pause(0.5) }
        pause(0.3)
    }
    _ = selectInput("com.apple.keylayout.ABC")
    print("type dialog=\(args[3]) letters=\(letters) ko=\(korean ? 1 : 0) typed=\(got)/\(count) \(dismiss)Closed=\(closed)/\(count) seen=\(seen.map { String($0.prefix(40)) })")
}

/// sub <pid> <dx,dy> <item-dy> <count> [switch]: right-click, release, rest on a submenu item.
/// Passes when a second menu window (the submenu) is on screen.
func sub() {
    let pid = pid_t(args[2])!
    let r = hud(pid)
    let p = args[3].split(separator: ",").compactMap { Double($0) }
    let point = CGPoint(x: r.minX + p[0], y: r.minY + p[1])
    let item = CGPoint(x: point.x - 100, y: point.y + Double(args[4])!)
    let count = Int(args[5])!
    let switchFirst = args.count > 6 && args[6] == "switch"
    var opened = 0
    var missed: [Int] = []
    var late = 0
    func menus() -> Int { windows(pid).filter { w in layer(w) >= menuLevel && (bounds(w)?.height ?? 0) >= 20 }.count }
    for _ in 1...count {
        closeMenu(pid)
        mouse(.mouseMoved, point, button: .left); pause(0.05)
        if switchFirst { _ = front("com.apple.finder"); pause(Double(ProcessInfo.processInfo.environment["SWITCH_PAUSE"] ?? "0.03")!) }
        mouse(.rightMouseDown, point); pause(0.12); mouse(.rightMouseUp, point); pause(0.3)
        for i in 1...10 {
            let t = Double(i) / 10
            mouse(.mouseMoved, CGPoint(x: point.x + (item.x - point.x) * t, y: point.y + (item.y - point.y) * t), button: .left)
            pause(0.03)
        }
        let until = Date().addingTimeInterval(1.2)
        var seen = false
        while Date() < until { if menus() >= 2 { seen = true; break }; pause(0.01) }
        if !seen {
            mouse(.mouseMoved, CGPoint(x: item.x - 3, y: item.y + 1), button: .left)
            let later = Date().addingTimeInterval(0.8)
            while Date() < later { if menus() >= 2 { late += 1; break }; pause(0.01) }
        }
        if seen { opened += 1 } else { missed.append(menus()) }
        closeMenu(pid); pause(0.2)
    }
    print("sub zone=\(args[3]) item=\(args[4]) switch=\(switchFirst ? 1 : 0) submenu=\(opened)/\(count) menusOnMiss=\(missed) openedAfterWiggle=\(late)")
}

if args.count > 1, args[1] == "rclick" { rclick() }
else if args.count > 1, args[1] == "sub" { sub() }
else if args.count > 1, args[1] == "type" { typeDialog() }
else if args.count > 1, args[1] == "pick" { pick() }
else if args.count > 1, args[1] == "input" { print(selectInput(args[2]) ? "selected \(args[2])" : "failed \(args[2])") }
else if args.count > 1, args[1] == "keys" {
    // keys <word> : type ASCII letters as hardware keys, 25ms apart, then Return if args[3] == "return".
    for ch in args[2] { if let c = keycodes[ch] { key(c); pause(0.025) } }
}
else { print("usage: see header") }
