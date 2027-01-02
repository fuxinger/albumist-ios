#if ALBUMIST_OWNER
import Testing
import UIKit
@testable import Albumist

/// The walk through the new start page (`VoyageProbe.Walk`), its part at the search.
extension VoyageProbe.Walk {
    /// The cross closes the page. Opened again: the line loose, tight, with half a word on it and with a whole one; then a trip is tapped, and the
    /// thread fetches it.
    func search() async throws {
        try await tap("voyage.search") { isThere("voyage.search.field") }
        try await wait(0.8)
        isLargeEnough(["voyage.search.close"], least: 28)
        try await tap("voyage.search.close") { pages == 1 && !isThere("voyage.search.field") }
        try await wait(0.8)
        try await tap("voyage.search") { isThere("voyage.search.field") }
        try await wait(1.5)
        isDarkToTheFoot(try await picture("searchLoose"), "searchLoose")
        #expect(!isThere("search.example") && !isThere("voyage.search.trip"), "the page is not calm: \(known)")
        let field = try #require(ScreenTree.views(in: window, of: UITextField.self).first, "no field")
        let line = ScreenTree.views(in: window, of: SilkView.self).first { $0.floor == nil }
        #expect(field.becomeFirstResponder())
        // The first keyboard of a Mac takes its time.
        let isTight = await VoyageProbe.until(8) { (line?.pace.pictures ?? 0) > 5 && line?.isMoving == false }
        #expect(isTight, "the line stays loose")
        print("VOYAGE_FACT \(look) the line tightens: \(line?.pace.line ?? "no thread")")
        try await picture("searchTight")
        field.insertText("Me")
        try #require(await VoyageProbe.until(8) { isThere("voyage.search.trip") }, "„Me“ finds no trip: \(known)")
        try await wait(1)
        try await picture("searchHalf")
        field.insertText("er")
        try await wait(1.6)
        isDarkToTheFoot(try await picture("searchHits"), "searchHits")
        let rows = ScreenTree.objects(in: window).filter { ScreenTree.identifier(of: $0) == "voyage.search.trip" }
        print("VOYAGE_FACT \(look) found: \(rows.map { "\($0.accessibilityLabel ?? "") at \($0.accessibilityFrame)" })")
        #expect(rows.count == 3, "\(rows.count) trips at the sea")
        if look == .usual { isLargeEnough(["voyage.search.trip"]) }
        try await fetches(try #require(rows.last, "nothing to tap"))
    }

    /// The search with a word on the line, its hits, and no keyboard.
    func asks(for word: String) async throws {
        try await tap("voyage.search") { isThere("voyage.search.field") }
        try await wait(1)
        let field = try #require(ScreenTree.views(in: window, of: UITextField.self).first, "no field")
        #expect(field.becomeFirstResponder())
        try await wait(1)
        field.insertText(word)
        try #require(await VoyageProbe.until(12) { isThere("voyage.search.trip") }, "„\(word)“ finds no trip: \(known)")
        field.resignFirstResponder()
        try await wait(2.5)
    }

    /// A tap on a trip that was found: the search closes, the page is dark, and the thread brings that trip's photo.
    private func fetches(_ row: NSObject) async throws {
        let name = try #require(row.accessibilityLabel)
        #expect(row.accessibilityActivate(), "the row took no tap")
        try #require(await VoyageProbe.until(8) { pages == 1 && silk != nil }, "the search stays")
        let strip = try strip, last = strip.contentSize.width - window.bounds.width
        try #require(await VoyageProbe.until(8) { strip.contentOffset.x < last - step / 2 }, "the page stays with the newest trip")
        // A moment later the thread is on its way with the photo.
        _ = await VoyageProbe.until(20) { silk?.now.picture.shots.isEmpty == false }
        try await wait(0.3)
        try await picture("searchFetching")
        try await photos()
        try await picture("searchFetched")
        let shown = VoyageProbe.object("voyage.open", in: window)?.accessibilityLabel ?? ""
        #expect(shown.hasPrefix(String(name.prefix(5))), "asked for \(name), there is \(shown)")
        // Back to the newest for what comes next.
        strip.contentOffset.x = last
        try await photos()
    }
}
#endif
