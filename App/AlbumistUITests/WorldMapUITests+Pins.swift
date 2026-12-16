import XCTest
import UIKit

/// Where the map's pins stand (Fuchs' iPhone, 4.12.2026: the bar's "Deine Welt" covered a region's pin, and the group
/// "2 Weltgegenden" covered another region's; no test had looked where the pins stand on the screen). The numbers
/// behind it are `MapScreenTests` on Linux; this looks at the screen Apple's map draws.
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
    /// is above the sheet's top (the title's top less the sheet's 24 points above it, `mapSheetTop`; before A106 the
    /// title was looked for in the app's snapshot, which never held it, so this was never checked). The pins come from
    /// one snapshot of the app; they are the map's annotations, drawn with or without map tiles. Waits for the camera to settle first
    /// (a move takes 1.1 s; the pins are grouped for where it goes when it starts and again where it ends).
    func pinsStayClear(_ step: String) {
        _ = UITestWait.holds(timeout: 1.5, interval: 0.5) { false }
        guard let root = try? app.snapshot() else {
            print("UI_STEP_MISSING pins clear \(step) (no snapshot)")
            return
        }
        var pins: [CGRect] = []
        var bar: [CGRect] = []
        var stack = [root]
        while let node = stack.popLast() {
            if node.identifier.hasPrefix("worldmap.pin.") { pins.append(node.frame) }
            if ["worldmap.all", "worldmap.close"].contains(node.identifier) { bar.append(node.frame) }
            stack.append(contentsOf: node.children)
        }
        let window = app.windows.firstMatch.frame
        let shown = pins.filter { $0.intersects(window) }
        let sheetTop = mapSheetTop()
        print("UI_FACT map pins \(step): \(shown.count) on screen \(shown.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" }), "
              + "bar ends \(bar.map { Int($0.maxY) }), sheet top \(sheetTop.map { Int($0) } ?? -1)")
        // The demo library's trips always have a pin between the bar and the sheet (A106: at the largest text the map slid
        // down and its pins went under the sheet; the step only said so, and the run stayed green).
        guard !shown.isEmpty else {
            print("UI_STEP_MISSING pins clear \(step) (no pin on screen)")
            XCTFail("\(step): no pin of the map stands on the screen")
            return
        }
        for (index, pin) in shown.enumerated() {
            // A point of slack: two marks may touch at their shadows.
            let mark = pin.insetBy(dx: 1, dy: 1)
            for other in shown[(index + 1)...] where mark.intersects(other.insetBy(dx: 1, dy: 1)) {
                XCTFail("\(step): two pins cover each other, \(pin) and \(other)")
            }
            for button in bar where mark.intersects(button) {
                XCTFail("\(step): a pin lies under the bar's button \(button): \(pin)")
            }
            if let sheetTop, pin.midY > sheetTop {
                XCTFail("\(step): a pin stands under the sheet (its top at \(Int(sheetTop))): \(pin)")
            }
        }
        print("UI_STEP_OK pins clear \(step)")
    }

    /// The bar over the map keeps one line at the largest text (before 1.12.2026 "Deine Welt" broke into one letter per
    /// line, about 450 pt tall, and covered the map and its pins; screenshot w6-map-largest). Looked at with a trip
    /// chosen, when the bar has both its buttons: "Alle Reisen" shows only then (Z246).
    func mapBarKeepsOneLine(_ look: String) {
        guard look == "largest" else { return }
        for identifier in ["worldmap.close", "worldmap.all"] {
            let button = page(identifier)
            guard UITestWait.appears(button, "\(identifier) at the largest text", timeout: 3) else { continue }
            let height = ((try? button.snapshot())?.frame ?? button.frame).height
            XCTAssertLessThan(height, 100, "The bar's \(identifier) is \(height) pt tall at the largest text")
        }
    }
}
