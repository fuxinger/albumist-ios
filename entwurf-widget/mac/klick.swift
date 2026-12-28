// A real mouse click on the simulator's window, without XCTest: klick X Y (points of the iPhone), prints the time.
import AppKit
let a = CommandLine.arguments.dropFirst().compactMap { Double($0) }
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
var frame = CGRect.zero
for w in list where (w[kCGWindowOwnerName as String] as? String) == "Simulator" {
    let r = CGRect(dictionaryRepresentation: w[kCGWindowBounds as String] as! CFDictionary) ?? .zero
    print("window", r, w[kCGWindowLayer as String] ?? "", w[kCGWindowName as String] ?? "")
    if r.height > frame.height { frame = r }
}
guard frame.height > 100 else { print("no window"); exit(1) }
let scale = frame.width / 402, top = frame.height - 874 * scale
guard a.count == 2 else { print("scale", scale, "bar", top); exit(0) }
let p = CGPoint(x: frame.minX + a[0] * scale, y: frame.minY + top + a[1] * scale)
CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
usleep(150_000)
let t = Date().timeIntervalSince1970
CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
usleep(60_000)
CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
print(String(format: "KLICK %.3f bei %.0f %.0f", t, p.x, p.y))
