#if ALBUMIST_OWNER
import Foundation
import SwiftUI
import Testing
import AlbumistCore
import AlbumistTestSupport
@testable import Albumist

/// The page „Großer Selbsttest“ of Fuchs' own builds (A226): before the first pass, while one runs and with a report to hand on, drawn as
/// every screen (`PREVIEW_JPEG screen-ownercheck-…`). Its words are German in every language of the run.
extension OwnerCheckTests {
    @Test(arguments: [
        ScreenVariant(name: "light-402", width: 402, height: 874, top: 62, bottom: 34),
        ScreenVariant(name: "dark-375-xxxl", dark: true, largest: true),
    ])
    func thePageInEachState(_ variant: ScreenVariant) async throws {
        let app = OwnerReport.App(version: "1.0 (131)", commit: "0", device: "iPhone19,1", system: "iOS 27.2", language: "de")
        let settings = OwnerReport.Settings(OrganizationSettings(), scope: .all)
        var report = OwnerReport(made: Fixture.date("2026-12-28 07:12"), app: app, library: .init(assets: [], settings: settings),
                                 decisions: .init(home: .init(mode: "automatic", former: []), answers: [], breaks: [], joins: [], takenOutOfTrips: [],
                                                  takenOut: [], declined: [], declinedGone: 0, renamed: 0, albums: 0),
                                 shown: .init(suggestions: [], others: [], numbers: []), checks: [], diagnosis: [])
        report.checks = (0..<39).map { .init(code: "S\($0)", isFault: true, count: $0 == 4 ? 2 : 0, why: nil, suggestions: [], seconds: 0.1) }
        var last = OwnerCheckSummary(report, seconds: 74, bytes: 2_140_000)
        last.photos = 34_120
        // „done“: a build that only shares; „sent“ and „waiting“: one that knows the inbox; „asks“: this build has looked, its questions come,
        // and a trial with real albums left something.
        let inbox = OwnerInbox("https://x.oraclecloud.com/p/made-up/n/space/b/inbox/o/")
        let name = "OwnerCheckPictures-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let films = OwnerFilms(defaults: defaults), screens = OwnerScreens(defaults: defaults)
        for name in ["first", "running", "done", "sent", "waiting", "asks"] {
            let state = name == "running" ? OwnerCheckStore.State.running(.detection, 0.42) : .resting
            var summary = ["done", "sent", "waiting", "asks"].contains(name) ? last : nil
            if name == "asks" { summary?.version = AppInfo.version }
            var sending = OwnerSending(hasBegun: true, checked: last.version, sent: .init(date: last.made, version: last.version, bytes: last.bytes))
            if name == "waiting" { sending.failure = .offline }
            let expected = Self.expected(name)
            if name == "asks" {
                let left = OwnerAlbumTrial.Outcome(made: last.made, build: AppInfo.version, end: .stopped, albums: 3, photos: 40, isLeft: true)
                defaults.set(try JSONEncoder().encode(left), forKey: "ownerCheck.albums")
            }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("owner-check-pictures")
            let store = OwnerCheckStore(folder: folder, defaults: defaults, inbox: ["sent", "waiting"].contains(name) ? inbox : nil)
            store.showForTesting(state, last: summary, hasReport: ["done", "waiting"].contains(name), sending: sending)
            let page = OwnerCheckView(store: store, films: films, screens: screens, albums: OwnerAlbums(defaults: defaults))
            // As tall as it takes to the button for the report: a list only makes the rows on the screen.
            let height: CGFloat = variant.largest ? 5_200 : 2_400
            let shown = try await ScreenRendering.render(NavigationRoot { page }, variant, height: height,
                                                         model: ScreenFixture.model(), expecting: expected)
            defer { shown.close() }
            ScreenRendering.emit("screen-ownercheck-\(name)-\(variant.name)", shown)
            let elements = shown.elements()
            for id in expected { #expect(elements.contains { $0.identifier == id }, "\(name): \(id) was not read back") }
        }
    }

    /// What each state of the page has to have.
    private static func expected(_ name: String) -> [String] {
        let start = ["ownerCheck.everything", "ownerCheck.start"]
        return switch name {
        case "running": ["ownerCheck.progress", "ownerCheck.cancel"]
        case "done": start + ["ownerCheck.screens", "ownerCheck.films", "ownerCheck.albums", "ownerCheck.share"]
        case "sent": start + ["ownerCheck.byItself"]
        case "waiting": start + ["ownerCheck.byItself", "ownerCheck.send", "ownerCheck.share"]
        case "asks": start + ["ownerCheck.right", "ownerCheck.wrong", "ownerCheck.albumsTidyUp", "ownerCheck.albums"]
        default: start
        }
    }
}
#endif
