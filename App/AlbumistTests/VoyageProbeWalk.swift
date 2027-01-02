#if ALBUMIST_OWNER
import QuartzCore
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistMap
@testable import Albumist

extension VoyageProbe {
    /// One walk through the pages.
    @MainActor
    struct Walk {
        let window: UIWindow
        let look: VoyageLookOf
        let model: AppModel

        private let began = CACurrentMediaTime()

        /// The picture, and when it was: so the log says where a slow walk lost its time.
        @discardableResult
        private func picture(_ name: String) async throws -> UIImage {
            let from = CACurrentMediaTime(), shown = try await VoyageProbe.shot(window), until = CACurrentMediaTime()
            VoyageProbe.keep(shown, as: "\(name)-\(look.rawValue)", window)
            print("VOYAGE_FACT \(look) \(name) at \(String(format: "%.1f s, drawn in %.1f s", from - began, until - from))")
            return shown
        }

        /// The dark ground reaches the screen's edge, beside the keyboard too: there was a white strip.
        private func isDarkToTheFoot(_ shown: UIImage, _ name: String) {
            guard let whole = shown.cgImage, let foot = whole.cropping(to: CGRect(x: 0, y: whole.height - 2, width: 16, height: 2)) else { return }
            var grey = [UInt8](repeating: 255, count: 1)
            CGContext(data: &grey, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?
                .draw(foot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            #expect(grey[0] < 140, "\(name): the foot of the page is \(grey[0]) of 255 bright")
        }

        /// Large enough for a finger, and on the screen.
        private func isLargeEnough(_ ids: [String], least: Double = 44) {
            let all = ScreenTree.objects(in: window)
            for id in ids {
                let place = all.last { ScreenTree.identifier(of: $0) == id }?.accessibilityFrame ?? .zero
                print("VOYAGE_FACT \(look) \(id) at \(place) of \(window.bounds)")
                #expect(place.width >= least && place.height >= least && window.bounds.contains(place.insetBy(dx: 1, dy: 1)), "\(id) at \(place)")
            }
        }

        /// Every photo near the one in the middle is there.
        func photos() async throws {
            #expect(await VoyageProbe.photosAreThere(model, in: window), "a photo is missing")
            try await wait(0.8)
            await rests()
        }

        /// The photo has come out of the dark, and the thread lies in it.
        private func rests() async {
            let isStill = await VoyageProbe.until(8) { silk?.isMoving == false }
            #expect(isStill, "the thread does not come to rest: \(silk?.pace.line ?? "there is none")")
        }

        /// The start page's own thread, over its photos.
        private var silk: SilkView? { ScreenTree.views(in: window, of: SilkView.self).first { $0.floor != nil } }

        private func wait(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }
        private func tap(_ id: String, until isDone: () -> Bool) async throws { try await VoyageProbe.tap(id, in: window, until: isDone) }
        private func isThere(_ id: String) -> Bool { VoyageProbe.object(id, in: window) != nil }
        private var pages: Int { VoyageProbe.pages(in: window) }
        private var known: [String] { VoyageProbe.known(window).sorted() }
        private var step: Double { window.bounds.width + VoyageRoom.gap }

        private var strip: UIScrollView {
            get throws { try #require(ScreenTree.views(in: window, of: UIScrollView.self).max { $0.contentSize.width < $1.contentSize.width }) }
        }

        /// The page itself: the photo, and the earth under it.
        private var pull: UIScrollView {
            get throws {
                let high = ScreenTree.views(in: window, of: UIScrollView.self).filter { $0.bounds.height > window.bounds.height - 1 }
                return try #require(high.max { $0.contentSize.height < $1.contentSize.height })
            }
        }

        private func goBack(to count: Int) async throws {
            VoyageProbe.stack(in: window)?.popViewController(animated: false)
            try #require(await VoyageProbe.until(5) { pages == count }, "no way back to \(count) pages")
            try await wait(0.7)
        }

        func firstDay() async throws {
            try #require(await VoyageProbe.until(10) { isThere("voyage.first.title") }, "no first day: \(known)")
            try await wait(3)
            try await picture("first")
            try await below()
            // In the largest letters its words still fit on the page.
            let pull = try pull
            pull.contentOffset.y = 0
            window.rootViewController?.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
            try await wait(1)
            try await picture("firstLargest")
            for id in ["voyage.first.title", "voyage.first.empty"] {
                let place = VoyageProbe.object(id, in: window)?.accessibilityFrame ?? .zero
                #expect(place.height > 0 && window.bounds.contains(place), "\(id) at \(place)")
            }
        }

        func start() async throws {
            try #require(await VoyageProbe.until(15) { isThere("voyage.open") }, "the page did not draw: \(known)")
            #expect(model.voyageTrips.count >= 5, "\(model.voyageTrips.count) trips")
            try await photos()
            try await picture("start")
            print("VOYAGE_FACT \(look) \(model.voyageTrips.count) trips, on the page \(known)")
            print("VOYAGE_FACT words \(ScreenTree.objects(in: window).compactMap(\.accessibilityLabel))")
            isLargeEnough(["voyage.film", "voyage.older"])
            // The bar's own buttons: UIKit names the sign alone, the round glass around it is 44 points wide.
            isLargeEnough(["voyage.search", "voyage.world"], least: 28)
            // The page lies exactly on the screen (it was 136 points higher, and its button below the edge).
            let photo = VoyageProbe.object("voyage.open", in: window)?.accessibilityFrame ?? .zero
            print("VOYAGE_FACT \(look) the photo at \(photo)")
            #expect(abs(photo.minY) < 1 && abs(photo.height - window.bounds.height) < 1, "the page lies at \(photo)")
        }

        /// The iPhone is turned in the hand, to one side and to the other, and laid on a table: the silk goes along, and rests when the hand does.
        func tilts(_ hand: VoyageHand) async throws {
            let silk = try #require(silk, "no thread"), before = silk.now.picture.threads.last
            func moved() -> Double {
                let ways = zip(silk.now.picture.threads.last?.way.points ?? [], before?.way.points ?? []).map { $0.x - $1.x }
                return ways.max { abs($0) < abs($1) } ?? 0
            }
            // It asks the sensors a moment after the page came, and answers once the hand was still.
            try await wait(2)
            hand.turns = 30
            try await wait(0.6)
            hand.turns = 0
            try await wait(0.8)
            try await picture("tiltedRight")
            let right = moved(), drawn = silk.pace.tilted
            try await wait(0.5)
            #expect(silk.pace.tilted == drawn && drawn > 5, "\(drawn) pictures while it was turned, \(silk.pace.tilted) after a rest")
            hand.turns = -30
            try await wait(1.2)
            hand.turns = 0
            try await wait(0.8)
            try await picture("tiltedLeft")
            print("VOYAGE_FACT \(look) tilted to the right it moves \(right) points, to the left \(moved()), \(silk.pace.line)")
            #expect(right > 1 && moved() < -1)
            hand.isFlat = true
            #expect(await VoyageProbe.until(5) { abs(moved()) < 0.01 }, "on the table it does not come back")
        }

        /// As a finger draws the next photo in: the thread comes to it, is pulled and brings the photo. Then held between the two, and let go.
        func betweenTwoPhotos(_ names: [Int: String] = [8: "swiped8", 14: "swiped14"]) async throws {
            let strip = try strip, last = strip.contentOffset.x, thread = VoyageStrip.latest, high = window.bounds.height * 0.54
            #expect(abs(last / step - Double(model.voyageTrips.count - 1)) < 0.01, "it begins at \(last / step), not with the newest")
            for beat in 1...14 {
                let way = step * 0.5 * VoyageGlobe.smooth(Double(beat), 0, 14)
                thread?.touch = CGPoint(x: 30 + way, y: high)
                strip.contentOffset.x = last - way
                try await wait(0.016)
                if look == .usual, let name = names[beat] { try await picture(name) }
            }
            try await wait(0.8)
            try await picture("between")
            thread?.touch = nil
            strip.contentOffset.x = last
            try await wait(1)
            await rests()
        }

        /// What is laid beside the draft.
        func sharp(_ name: String = "sharp") async throws {
            try #require(await VoyageProbe.until(20) { isThere("voyage.open") }, "the page did not draw: \(known)")
            try await photos()
            try await picture("\(name)0")
            if name == "sharp" { try await sharpBetween() }
            let strip = try strip, last = strip.contentOffset.x
            for number in 1..<model.voyageTrips.count {
                try await tap("voyage.older") { abs(strip.contentOffset.x - (last - step * Double(number))) < 1 }
                try await wait(1)
                try await photos()
                try await picture("\(name)\(number)")
            }
        }

        private func sharpBetween() async throws {
            try await betweenTwoPhotos([:])
            let pull = try pull
            _ = await VoyageProbe.until(20) { live?.earth.still != nil }
            try await tap("voyage.world") { abs(pull.contentOffset.y - window.bounds.height) < 1 }
            try await wait(1.5)
            try await picture("sharpBelow")
            pull.contentOffset.y = 0
            try await wait(1)
            try await search()
        }

        /// The button „Frühere Reise“: the thread hears of every step of the way.
        func older() async throws {
            let strip = try strip, last = strip.contentOffset.x, silk = try #require(silk, "no thread"), before = silk.pace.pictures
            try await tap("voyage.older") { abs(strip.contentOffset.x - (last - step)) < 1 }
            try await wait(2.5)
            let drawn = silk.pace.pictures - before
            print("VOYAGE_FACT \(look) thread while the button moves the photos: \(drawn) pictures, rests \(!silk.isMoving), \(silk.pace.line)")
            #expect(drawn > 30, "the thread did not go along")
            #expect(!silk.isMoving, "the thread does not come to rest")
            for number in 1...min(4, model.voyageTrips.count - 2) {
                if number > 1 { try await tap("voyage.older") { abs(strip.contentOffset.x - (last - step * Double(number))) < 1 } }
                try await wait(1)
                try await photos()
                try await picture("older\(number)")
            }
        }

        /// Pulled up by hand, a quarter at a time, and then with the button.
        func below() async throws {
            let pull = try pull, height = Double(window.bounds.height)
            let whole = pull.contentSize.height
            #expect(abs(pull.contentOffset.y) < 1 && whole > height * 2 - 1, "it lies at \(pull.contentOffset.y) of \(whole)")
            let isDrawn = await VoyageProbe.until(20) { live?.earth.still != nil }
            print("VOYAGE_FACT \(look) \(VoyageEarth.reportLine), below \(pull.contentSize.height - height)")
            try #require(isDrawn, "the earth was not drawn")
            let still = live?.earth.still?.cgImage, row = (still?.dataProvider?.data as Data?)?.prefix((still?.width ?? 0) * 4)
            #expect(row?.isEmpty == false && row?.allSatisfy { $0 == 0 } == true, "the glow over the earth ends with an edge")
            for part in look == .usual ? [0.2, 0.45, 0.7] : [0.45] {
                pull.contentOffset.y = height * part
                try await wait(0.6)
                try await picture("pull\(Int(part * 100))")
            }
            pull.contentOffset.y = 0
            try await wait(0.6)
            print("VOYAGE_FACT \(look) before the globe is tapped it lies at \(pull.contentOffset.y)")
            try await tap("voyage.world") { abs(pull.contentOffset.y - height) < 1 }
            try await wait(1.5)
            try await picture("below")
            print("VOYAGE_FACT \(look) under the photo: \(known)")
            if look == .usual { isLargeEnough(["voyage.trips", "voyage.albums", "voyage.history"]) }
            let rest = pull.contentSize.height - height * 2
            guard rest > 1 else { return }
            pull.contentOffset.y = height + rest
            try await wait(0.6)
            try await picture("belowEnd")
            pull.contentOffset.y = height
            try await wait(0.3)
        }

        private var live: VoyageEarthLive? { ScreenTree.views(in: window, of: VoyageEarthLive.self).first }

        /// As a finger does: taken, turned a little at every beat, let go.
        func turnsTheEarth() async throws {
            let live = try #require(live, "no earth"), earth = live.earth
            try #require(await VoyageProbe.until(15) { earth.brush != nil }, "nothing to turn it with")
            #expect(earth.isLive, "it rose without being drawn anew")
            let before = try #require(earth.globe).middle.longitude
            live.isTaken()
            for _ in 0..<60 {
                live.isTurned(by: 4)
                try await wait(0.016)
            }
            live.isLeft(at: 900)
            try await wait(0.2)
            try await picture("turned")
            try await wait(3)
            let after = try #require(earth.globe).middle.longitude
            print("VOYAGE_FACT the earth turned from \(before) to \(after), \(earth.brush?.textures.megabytes ?? 0) MB: \(live.pace.line)")
            #expect(remainder(before - after, 360) > 20, "it did not turn")
        }
    }
}

// What the page opens, and what comes over it.
extension VoyageProbe.Walk {
    /// The ways under the earth, there and back.
    func rows() async throws {
        for row in ["voyage.trips", "voyage.suggestions", "voyage.albums", "voyage.history", "voyage.settings"] {
            try await tap(row) { pages == 2 }
            try await wait(1)
            try await picture(String(row.dropFirst(7)))
            try await goBack(to: 1)
        }
        let pull = try pull
        #expect(abs(pull.contentOffset.y - window.bounds.height) < 1, "back it lies at \(pull.contentOffset.y)")
        try await picture("back")
    }

    /// After „Anlegen“ the note with „Rückgängig“ stands on an opened page and on the start page too, whole and on the screen. No album is made here:
    /// the walk only shows the note (`QuickCreateTests` hold what it does).
    func undoNote() async throws {
        let trip = try #require(model.voyageTrips.last), state = QuickCreateState.shared
        let plan = OrganizationPlanner().makePlan(from: [ConfirmedProposal(proposal: trip, decision: .createNew(title: "Eine Reise", folderPath: nil))],
                                                  inventory: CollectionInventory(), overrides: OverrideSet())
        let note = try #require(QuickCreateBanner(plan: plan, proposalID: trip.id))
        defer { state.banner = nil }
        try await tap("voyage.trips") { pages == 2 }
        state.banner = note
        try #require(await VoyageProbe.until(5) { isThere("quickCreate.undo") }, "no way back on an opened page: \(known)")
        try await wait(1)
        try await picture("notePage")
        // Does an opened page know of the note? Its list then ends above it.
        let ends = ScreenTree.views(in: window, of: UIScrollView.self).map { Int($0.adjustedContentInset.bottom) }
        print("VOYAGE_FACT \(look) the opened page's lists end \(ends) above the screen's foot, the edge is \(window.safeAreaInsets.bottom)")
        isLargeEnough(["quickCreate.undo"], least: 28)
        try await goBack(to: 1)
        state.banner = note
        let pull = try pull, height = pull.contentOffset.y
        for (place, name) in [(height, "noteBelow"), (0, "noteStart")] {
            pull.contentOffset.y = place
            try #require(await VoyageProbe.until(5) { isThere("quickCreate.undo") }, "no way back on the start page: \(known)")
            try await wait(1)
            // Under the earth the last row is a pull away where the screen is low.
            if place > 0 { pull.contentOffset.y = pull.contentSize.height - window.bounds.height }
            try await wait(0.5)
            try await picture(name)
            isLargeEnough(["quickCreate.undo"], least: 28)
            // What is under it makes room.
            let button = VoyageProbe.object(place > 0 ? "voyage.settings" : "voyage.film", in: window)?.accessibilityFrame ?? .zero
            let way = VoyageProbe.object("quickCreate.undo", in: window)?.accessibilityFrame ?? .zero
            #expect(button.height > 0 && button.maxY <= way.minY, "\(name): the note lies on the button, \(way) on \(button)")
        }
        pull.contentOffset.y = height
    }

    /// Up again: the photo as it was, and the earth as its still picture has it.
    func photoAgain() async throws {
        let pull = try pull
        pull.contentOffset.y = 0
        try await wait(1)
        await rests()
        #expect(live?.earth.isLive == false, "the earth is still drawn anew")
    }

    /// The line loose, tight, with half a word on it and with a whole one; then a trip is tapped, and the thread fetches it.
    func search() async throws {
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

    /// A tap on the photo, and what waits for the person: the capsule, and today's cards behind it.
    func tripAndNeeds() async throws {
        try await tap("voyage.open") { pages == 2 }
        try await wait(1.5)
        try await picture("trip")
        try await goBack(to: 1)
        model.recheckedSuggestions = 3
        try #require(await VoyageProbe.until(5) { isThere("voyage.need") }, "no capsule: \(known)")
        try await wait(0.7)
        try await picture("need")
        try await tap("voyage.need") { window.rootViewController?.presentedViewController != nil }
        try await wait(1.5)
        try await picture("needs")
        model.recheckedSuggestions = 0
        try #require(await VoyageProbe.until(5) { window.rootViewController?.presentedViewController == nil }, "the sheet stays though nothing waits")
        let pull = try pull
        try await tap("voyage.world") { abs(pull.contentOffset.y - window.bounds.height) < 1 }
        try await tap("voyage.world") { pages == 2 }
    }
}
#endif
