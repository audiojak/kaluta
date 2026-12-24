// Sends keys and clicks to one process and finds its windows, for
// scripts/shots/walk.sh. Events are posted to the process itself, never
// to whatever is in front, so nothing else on the Mac receives them.
//
//   kdrive windows PID            front to back: id x y width height
//   kdrive size PID W H           move the front window to 80,60 and size it
//   kdrive activate PID
//   kdrive key PID SPEC           return, esc, down, cmd+k, shift+r, j, 3, /
//   kdrive type PID TEXT
//   kdrive click PID X Y          points from the front window's top left
//   kdrive hkey PID SPEC          a key through the system, to whatever of
//                                 PID's has the keyboard (a popover, a
//                                 second window); refused unless in front
//   kdrive hclick PID X Y [right] the same, as a real click through the
//                                 system (a click posted to the process
//                                 does not reach a table or the sidebar);
//                                 refused unless PID's app is in front
//   kdrive hscroll PID X Y DX DY [steps]   a trackpad scroll, with phases
//   kdrive hdrag PID X1 Y1 X2 Y2 [ms]      press, move, release
//   kdrive hswipe PID X Y left|right [points]   a row swipe on a table
//   kdrive shot PID NAME          ask the demo to picture its own windows
//                                 (-KalutaWalkShots); for a shell that may
//                                 not picture the screen
//   kdrive press PID TEXT         press the demo's control whose spoken words
//                                 hold TEXT, wherever it is on the screen
//   kdrive say PID                what the app says to assistive software, as text
//   kdrive canshoot PID           exit 0 if this shell may picture the screen
import AppKit
import ApplicationServices

let args = CommandLine.arguments
guard args.count >= 3, let pidValue = Int32(args[2]) else {
    FileHandle.standardError.write(Data("usage: kdrive windows|size|activate|key|type|click PID …\n".utf8))
    exit(2)
}
let pid = pid_t(pidValue)

func windows() -> [(id: Int, bounds: CGRect)] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { w in
        guard (w[kCGWindowOwnerPID as String] as? Int32) == pid,
              (w[kCGWindowLayer as String] as? Int) == 0,
              let b = w[kCGWindowBounds as String] as? [String: CGFloat],
              let id = w[kCGWindowNumber as String] as? Int else { return nil }
        let rect = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
        return rect.width > 100 && rect.height > 60 ? (id, rect) : nil
    }
}

let keyCodes: [String: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11,
    "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21,
    "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31,
    "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42,
    ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "`": 50,
    "return": 36, "tab": 48, "space": 49, "delete": 51, "esc": 53,
    "left": 123, "right": 124, "down": 125, "up": 126,
]

func post(_ event: CGEvent?) {
    event?.postToPid(pid)
    usleep(40_000)
}

switch args[1] {
case "windows":
    for w in windows() {
        print(w.id, Int(w.bounds.minX), Int(w.bounds.minY), Int(w.bounds.width), Int(w.bounds.height))
    }
case "activate":
    NSRunningApplication(processIdentifier: pid)?.activate()
    usleep(300_000)
case "size":
    guard args.count == 5, let w = Double(args[3]), let h = Double(args[4]) else { exit(2) }
    let app = AXUIElementCreateApplication(pid)
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
    guard let first = (value as? [AXUIElement])?.first else {
        FileHandle.standardError.write(Data("kdrive: no window\n".utf8)); exit(1)
    }
    var origin = CGPoint(x: 80, y: 60)
    var size = CGSize(width: w, height: h)
    if let p = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(first, kAXPositionAttribute as CFString, p) }
    if let s = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(first, kAXSizeAttribute as CFString, s) }
case "key", "hkey":
    guard args.count == 4 else { exit(2) }
    let system = args[1] == "hkey"
    if system, NSWorkspace.shared.frontmostApplication?.processIdentifier != pid {
        NSRunningApplication(processIdentifier: pid)?.activate()
        usleep(400_000)
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            FileHandle.standardError.write(Data("kdrive: the app is not in front\n".utf8)); exit(1)
        }
    }
    var flags: CGEventFlags = []
    var name = ""
    for part in args[3].lowercased().split(separator: "+", omittingEmptySubsequences: false) {
        switch part {
        case "cmd": flags.insert(.maskCommand)
        case "shift": flags.insert(.maskShift)
        case "alt", "opt": flags.insert(.maskAlternate)
        case "ctrl": flags.insert(.maskControl)
        default: name = String(part)
        }
    }
    if args[3] == "+" || args[3].hasSuffix("++") { name = "=" ; flags.insert(.maskShift) }
    guard let code = keyCodes[name] else {
        FileHandle.standardError.write(Data("kdrive: no key \(args[3])\n".utf8)); exit(2)
    }
    let source = CGEventSource(stateID: .hidSystemState)
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
        event?.flags = flags
        if system { event?.post(tap: .cghidEventTap); usleep(40_000) } else { post(event) }
    }
case "type", "htype":
    // htype: through the system, so the text reaches whichever window
    // has the keyboard (a panel such as the palette), as hkey does.
    guard args.count == 4 else { exit(2) }
    let system = args[1] == "htype"
    if system, NSWorkspace.shared.frontmostApplication?.processIdentifier != pid {
        FileHandle.standardError.write(Data("kdrive: the app is not in front\n".utf8)); exit(1)
    }
    let source = CGEventSource(stateID: .hidSystemState)
    for scalar in args[3].utf16 {
        // htype sends the key's own code where it has one: a SwiftUI
        // field in a sheet takes no text from an event without it.
        let char = String(utf16CodeUnits: [scalar], count: 1)
        let code = system ? keyCodes[char == " " ? "space" : char.lowercased()] : nil
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code ?? 0), keyDown: down)
            var unit = scalar
            if code == nil { event?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &unit) }
            // No modifiers: one held for the step before (⌘K) is not this key's.
            if system { event?.flags = []; event?.post(tap: .cghidEventTap); usleep(40_000) } else { post(event) }
        }
    }
case "click":
    guard args.count == 5, let x = Double(args[3]), let y = Double(args[4]), let front = windows().first else { exit(2) }
    let point = CGPoint(x: front.bounds.minX + x, y: front.bounds.minY + y)
    let source = CGEventSource(stateID: .hidSystemState)
    for type in [CGEventType.leftMouseDown, .leftMouseUp] {
        post(CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left))
    }
case "hclick":
    guard args.count >= 5, let x = Double(args[3]), let y = Double(args[4]), let front = windows().first else { exit(2) }
    NSRunningApplication(processIdentifier: pid)?.activate()
    usleep(400_000)
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
          x >= 0, y >= 0, x <= front.bounds.width, y <= front.bounds.height else {
        FileHandle.standardError.write(Data("kdrive: the app is not in front, or the point is outside its window\n".utf8)); exit(1)
    }
    let point = CGPoint(x: front.bounds.minX + x, y: front.bounds.minY + y)
    let source = CGEventSource(stateID: .hidSystemState)
    let right = args.count == 6 && args[5] == "right"
    CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
    usleep(150_000)
    for type in right ? [CGEventType.rightMouseDown, .rightMouseUp] : [CGEventType.leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: right ? .right : .left)?.post(tap: .cghidEventTap)
        usleep(60_000)
    }
case "hscroll", "hdrag":
    // hscroll PID X Y DX DY [steps]: a two-finger scroll of that many
    // points in all, with a trackpad's phases (a table's row swipe and
    // its rubber band read them). hdrag PID X1 Y1 X2 Y2 [ms]: press, move
    // and release, over that long (a live resize from the window's edge).
    guard args.count >= 7, let x = Double(args[3]), let y = Double(args[4]),
          let a = Double(args[5]), let b = Double(args[6]), let front = windows().first else { exit(2) }
    NSRunningApplication(processIdentifier: pid)?.activate()
    usleep(400_000)
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
        FileHandle.standardError.write(Data("kdrive: the app is not in front\n".utf8)); exit(1)
    }
    let source = CGEventSource(stateID: .hidSystemState)
    let start = CGPoint(x: front.bounds.minX + x, y: front.bounds.minY + y)
    CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: start, mouseButton: .left)?.post(tap: .cghidEventTap)
    usleep(200_000)
    if args[1] == "hscroll" {
        let steps = args.count > 7 ? max(Int(args[7]) ?? 20, 2) : 20
        for step in 0...steps {
            // Began, changed …, ended (NSEvent.Phase raw values 1, 2, 4).
            let phase: Int64 = step == 0 ? 1 : step == steps ? 4 : 2
            // The first event carries movement: a table reads the swipe's
            // direction from it.
            let dx = step == steps ? 0 : Int32((a / Double(steps)).rounded())
            let dy = step == steps ? 0 : Int32((b / Double(steps)).rounded())
            guard let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0) else { continue }
            event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
            event.location = start
            event.post(tap: .cghidEventTap)
            usleep(20_000)
        }
    } else {
        let end = CGPoint(x: front.bounds.minX + a, y: front.bounds.minY + b)
        let total = args.count > 7 ? Double(args[7]) ?? 600 : 600
        let steps = 40
        CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: start, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(100_000)
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            let point = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
            CGEvent(mouseEventSource: source, mouseType: .leftMouseDragged, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
            usleep(useconds_t(total * 1000 / Double(steps)))
        }
        CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: end, mouseButton: .left)?.post(tap: .cghidEventTap)
    }
case "hswipe":
    // hswipe PID X Y left|right [points]: a two-finger swipe over a table
    // row. A table tracks a row swipe from the scroll-gesture events a
    // trackpad sends beside its scroll events (event type 29, kind 6,
    // movement in field 113, phase in field 132); scroll events alone
    // start the swipe but never move the row. Left shows the trailing
    // actions, right the leading ones; past the row's width it runs the
    // action.
    guard args.count >= 6, let x = Double(args[3]), let y = Double(args[4]),
          args[5] == "left" || args[5] == "right", let front = windows().first else { exit(2) }
    NSRunningApplication(processIdentifier: pid)?.activate()
    usleep(400_000)
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
        FileHandle.standardError.write(Data("kdrive: the app is not in front\n".utf8)); exit(1)
    }
    let source = CGEventSource(stateID: .hidSystemState)
    let point = CGPoint(x: front.bounds.minX + x, y: front.bounds.minY + y)
    CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
    usleep(200_000)
    let points = args.count > 6 ? Double(args[6]) ?? 120 : 120
    let each: Int32 = args[5] == "left" ? 3 : -3
    let steps = max(Int(points / 3), 2)
    func field(_ raw: UInt32) -> CGEventField { CGEventField(rawValue: raw)! }
    for step in 0...steps {
        let phase: Int64 = step == 0 ? 1 : step == steps ? 4 : 2
        let delta: Int32 = step == steps ? 0 : each
        if let gesture = CGEvent(source: source) {
            gesture.setIntegerValueField(field(55), value: 29)
            gesture.setIntegerValueField(field(110), value: 6)
            gesture.setDoubleValueField(field(113), value: Double(delta))
            gesture.setIntegerValueField(field(132), value: phase)
            gesture.location = point
            gesture.post(tap: .cghidEventTap)
        }
        if let scroll = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: delta, wheel3: 0) {
            scroll.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            scroll.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
            scroll.location = point
            scroll.post(tap: .cghidEventTap)
        }
        usleep(20_000)
    }
case "shot":
    guard args.count == 4 else { exit(2) }
    DistributedNotificationCenter.default().postNotificationName(
        Notification.Name("org.kaluta.walk.shot"), object: args[3], userInfo: nil, deliverImmediately: true)
case "say", "press":
    // What the app says to assistive software, read from outside it; and
    // a press on the control whose words hold TEXT, wherever it is.
    func attribute(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
    }
    func words(_ e: AXUIElement) -> [String] {
        var parts = [(attribute(e, kAXRoleAttribute) as? String ?? "").replacingOccurrences(of: "AX", with: "")]
        for name in [kAXDescriptionAttribute, kAXTitleAttribute, kAXValueAttribute] {
            if let text = attribute(e, name) as? String, !text.isEmpty, !parts.contains(text) {
                parts.append(text.replacingOccurrences(of: "\n", with: " "))
            }
        }
        return parts
    }
    func children(_ e: AXUIElement) -> [AXUIElement] {
        (attribute(e, kAXChildrenAttribute) as? [AXUIElement] ?? []).filter { !CFEqual($0, e) }
    }
    func say(_ e: AXUIElement, _ depth: Int) {
        guard depth < 60, attribute(e, kAXRoleAttribute) as? String != "AXMenuBar" else { return }
        let parts = words(e)
        if parts.count > 1 { print(String(repeating: "  ", count: min(depth, 12)) + parts.joined(separator: " | ")) }
        for child in children(e) { say(child, depth + 1) }
    }
    func find(_ e: AXUIElement, _ wanted: String, _ starts: Bool, _ depth: Int) -> AXUIElement? {
        guard depth < 60, attribute(e, kAXRoleAttribute) as? String != "AXMenuBar" else { return nil }
        var actions: CFArray?
        AXUIElementCopyActionNames(e, &actions)
        if (actions as? [String] ?? []).contains(kAXPressAction) {
            let said = words(e).dropFirst().joined(separator: " | ").lowercased()
            if starts ? said.hasPrefix(wanted) : said.contains(wanted) { return e }
        }
        for child in children(e) { if let found = find(child, wanted, starts, depth + 1) { return found } }
        return nil
    }
    let app = AXUIElementCreateApplication(pid)
    // On a locked screen the system shows no windows to this reader.
    guard !(attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []).isEmpty else {
        FileHandle.standardError.write(Data("kdrive: the app shows no windows (is the screen locked?)\n".utf8)); exit(1)
    }
    if args[1] == "say" { say(app, 0); break }
    guard args.count == 4 else { exit(2) }
    // The newest window first: a popover or sheet before what is under it.
    let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
    // What starts with the words before what only holds them: "Minutes
    // of mail" is the tile, not the headline that mentions minutes.
    let wanted = args[3].lowercased()
    guard let found = windows.lazy.compactMap({ find($0, wanted, true, 0) }).first
            ?? windows.lazy.compactMap({ find($0, wanted, false, 0) }).first else {
        FileHandle.standardError.write(Data("kdrive: nothing to press says \(args[3])\n".utf8)); exit(1)
    }
    // Read before the press: the control may be gone after it.
    let name = words(found).joined(separator: " | ")
    guard AXUIElementPerformAction(found, kAXPressAction as CFString) == .success else {
        FileHandle.standardError.write(Data("kdrive: \(name) refused the press\n".utf8)); exit(1)
    }
    print("pressed", name)
case "canshoot":
    exit(CGPreflightScreenCaptureAccess() ? 0 : 1)
default:
    exit(2)
}
