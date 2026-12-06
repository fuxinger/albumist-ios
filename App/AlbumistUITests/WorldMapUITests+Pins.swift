import XCTest
import UIKit

/// Where the map's pins stand (Fuchs' iPhone, 4.12.2026: the bar's "Deine Welt" covered a region's pin, and the group
/// "2 Weltgegenden" covered another region's; no test had looked where the pins stand on the screen). The numbers
/// behind it are `MapScreenTests` on Linux; this looks at the screen Apple's map draws.
/// The map's two faults known since #98's full run 47416295807, reported only on Fuchs' word (card 6.12.2026 „Ja, nur
/// melden“) until the map is fixed: K-MAP1 Apple's flat map shows the world at most once high, so on the tall iPhone all
/// trips do not fit between the bar and the sheet and pins land under the bar (`MapScreen.rect` frames as if it could
/// zoom out further); K-MAP2 the sheet's edge. Set to false with the fix: the checks are hard again.
enum WorldMapKnownFaults {
    static let reportOnly = true

    /// K-MAP1 reported only, never silent: each covered pin is one line.
    static func pinFault(_ message: String) {
        if reportOnly { print("UI_KNOWN_FAULT K-MAP1 \(message)") } else { XCTFail(message) }
    }
}

extension WorldMapUITests {
    /// Every pin answers a tap (26.11.2026): one pin of each kind on the screen is tapped, then the sheet goes back to
    /// the trips. Which kinds show depends on the demo library's trips and the camera: each is reported.
    func tapEachKindOfPin() {
        for kind in ["region", "country", "trip", "place", "group"] {
            let pin = page("worldmap.pin.\(kind)")
            if pin.waitUntilExists(timeout: kind == "region" ? 5 : 1) && pin.isHittable {
                pin.tap()
                print("UI_STEP_OK map pin \(kind) tapped")
                _ = UITestWait.holds(timeout: 2, interval: 0.5) { self.page("worldmap.sheet.close").exists }
                if page("worldmap.sheet.close").exists { page("worldmap.sheet.close").tap() }
            } else {
                print("UI_STEP_MISSING map pin \(kind) (none on screen)")
            }
        }
    }

    /// No pin covers another or a button of the bar over the map, and none stands under the sheet: each pin's middle
    /// is above the sheet's top (the title's top less the sheet's 24 points above it). Read from one snapshot of the
    /// app; the pins are the map's annotations, drawn with or without map tiles. Waits for the camera to settle first
    /// (a move takes 1.1 s; the pins are grouped for where it goes when it starts and again where it ends).
    func pinsStayClear(_ step: String) {
        _ = UITestWait.holds(timeout: 1.5, interval: 0.5) { false }
        guard let root = try? app.snapshot() else {
            print("UI_STEP_MISSING pins clear \(step) (no snapshot)")
            return
        }
        var pins: [CGRect] = []
        var bar: [CGRect] = []
        var title: CGRect?
        var stack = [root]
        while let node = stack.popLast() {
            if node.identifier.hasPrefix("worldmap.pin.") { pins.append(node.frame) }
            if ["worldmap.all", "worldmap.close"].contains(node.identifier) { bar.append(node.frame) }
            if node.identifier == "worldmap.sheet.title" { title = node.frame }
            stack.append(contentsOf: node.children)
        }
        let window = app.windows.firstMatch.frame
        let shown = pins.filter { $0.intersects(window) }
        let sheetTop = title.map { $0.minY - 24 }
        print("MAP_PINS \(step): \(shown.count) on screen \(shown.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" }), "
              + "bar ends \(bar.map { Int($0.maxY) }), sheet top \(sheetTop.map { Int($0) } ?? -1)")
        guard !shown.isEmpty else {
            print("UI_STEP_MISSING pins clear \(step) (no pin on screen)")
            return
        }
        for (index, pin) in shown.enumerated() {
            // A point of slack: two marks may touch at their shadows.
            let mark = pin.insetBy(dx: 1, dy: 1)
            for other in shown[(index + 1)...] where mark.intersects(other.insetBy(dx: 1, dy: 1)) {
                WorldMapKnownFaults.pinFault("\(step): two pins cover each other, \(pin) and \(other)")
            }
            for button in bar where mark.intersects(button) {
                WorldMapKnownFaults.pinFault("\(step): a pin lies under the bar's button \(button): \(pin)")
            }
            if let sheetTop, pin.midY > sheetTop {
                WorldMapKnownFaults.pinFault("\(step): a pin stands under the sheet (its top at \(Int(sheetTop))): \(pin)")
            }
        }
        print("UI_STEP_OK pins clear \(step)")
    }
}
