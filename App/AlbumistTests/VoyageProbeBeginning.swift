#if ALBUMIST_OWNER
import QuartzCore
import simd
import SwiftUI
import Testing
import UIKit
import AlbumistCore
@testable import Albumist

/// The first opening as a Mac shows it, once in the Mac proof (`FilmProofGate`): its words, the photos the thread brings, the place it comes back to,
/// and the start page at its end, without a jump.
extension ScreenImageTests {
    @Test(.enabled(if: FilmProofGate.isOn))
    func theFirstOpening() async throws { try await VoyageProbe.beginning(.usual) }

    @Test(.enabled(if: FilmProofGate.isOn))
    func theFirstOpeningInTheLargestText() async throws { try await VoyageProbe.beginning(.largest) }
}

extension VoyageProbe {
    /// The made-up trips with photos the analysis likes, and one place of the oldest trip seen again on a later one.
    static func telling(in folder: URL) throws -> AppModel {
        let model = try model(in: folder, of: told), trips = model.voyageTrips
        let first = try #require(trips.first), later = try #require(trips.first { $0.title == told["kyoto"]?.title })
        let place = model.facts.first { first.assetIDs.contains($0.id) }?.asset.location, back = model.facts.first { later.assetIDs.contains($0.id) }?.id
        model.setFactsForTesting(model.facts.map { fact in
            var fact = fact
            fact.aestheticsScore = 0.4
            if fact.id == back { fact.asset.location = place }
            return fact
        })
        return model
    }

    static func beginning(_ look: VoyageLookOf) async throws {
        guard AccessibilityHost.enabled else { throw ScreenRendering.RenderError.noAccessibility }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("voyage-\(UUID().uuidString)", isDirectory: true)
        let model = try telling(in: folder), stalls = VoyageStalls()
        VoyageSwitch.shared.beginsAgain()
        // In a test build it takes many seconds to see what stands in front in one photo.
        VoyageStory.patience = 100
        let window = try open(VoyageRoot(photos: FreePhotos(trips: told), front: front(look)), model, look)
        defer {
            VoyageStory.patience = 16
            stalls.ends()
            printPictures()
            VoyageSwitch.shared.beginningWasSeen()
            window.isHidden = true
            window.rootViewController = nil
            try? FileManager.default.removeItem(at: folder)
        }
        func picture(_ name: String) async throws { keep(try await shot(window), as: "\(name)-\(look.rawValue)", window) }
        try #require(await until(60) { VoyageStory.playing != nil }, "the opening does not begin: \(known(window))")
        let story = try #require(VoyageStory.playing), from = CACurrentMediaTime()
        #expect(object("voyage.beginning.skip", in: window) != nil, "no way out: \(known(window))")
        #expect(object("voyage.film", in: window) == nil, "the start page is spoken under it")
        for time in [2.4, 4.6, 6.6, 9.4] {
            #expect(await until(30) { story.time >= time || story.phase != .words })
            try await picture("opening\(Int(time * 10))")
        }
        try #require(await until(150) { story.score != nil }, "no photos came")
        let score = try #require(story.score)
        print("VOYAGE_FACT the opening's photos were ready after \(CACurrentMediaTime() - from) s")
        print("VOYAGE_FACT the opening: \(score.scenes.map { "\($0.kind) \($0.photo.id) \(String(format: "%.1f", $0.from))" })")
        #expect(score.again != nil && score.scenes.count > 5)
        for (number, time) in times(of: score).enumerated() {
            // It goes on from there, as the person sees it: what stands by itself under the years does too.
            story.goes(to: time)
            story.begins()
            try? await Task.sleep(for: .milliseconds(60))
            try await picture("photo\(number < 9 ? "0" : "")\(number + 1)")
        }
        try await touches(story, score, width: Double(window.bounds.width)) { try await picture("touched") }
        for share in [0.3, 0.7, 0.97] {
            story.goes(to: score.grows + (score.arrives - score.grows) * share)
            try await picture("grows\(Int(share * 100))")
        }
        let last = thread(in: window)
        story.begins()
        try #require(await until(20) { VoyageStory.playing == nil }, "it does not end")
        try #require(await until(10) { object("voyage.film", in: window) != nil }, "no start page after it: \(known(window))")
        try? await Task.sleep(for: .seconds(1.5))
        try await picture("after")
        goesOn(from: last, in: window, look)
        #expect(!VoyageSwitch.shared.beginningIsDue)
        print("VOYAGE_FACT \(look) the opening: \(UserDefaults.standard.string(forKey: VoyageStory.paceKey) ?? "no numbers")")
    }

    /// How far the start page's thread lies from the one of before, at its farthest point on the screen.
    private static func goesOn(from last: [SIMD2<Double>], in window: UIWindow, _ look: VoyageLookOf) {
        let moved = thread(in: window).filter { (0...Double(window.bounds.width)).contains($0.x) }
            .map { point in last.map { simd_distance($0, point) }.min() ?? .infinity }.max() ?? .infinity
        print("VOYAGE_FACT \(look) from the opening's last picture to the start page the thread moved \(moved) points")
        #expect(moved < 8, "the thread jumps when the start page comes")
    }

    /// The points of the topmost thread.
    private static func thread(in window: UIWindow) -> [SIMD2<Double>] {
        let silk = ScreenTree.views(in: window, of: SilkView.self).first { $0.floor != nil }
        return silk?.now.picture.threads.last?.way.points.map { SIMD2($0.x, $0.y) } ?? []
    }

    /// A finger on the two photos of one place brings the older one back.
    private static func touches(_ story: VoyageStory, _ score: VoyageTaleScore, width: Double, picture: () async throws -> Void) async throws {
        guard let again = score.again else { return }
        story.goes(to: again.stands + 0.3)
        story.begins()
        try #require(await until(5) { story.isAgain }, "the two photos do not stand")
        story.touches(width * 0.3)
        #expect(await until(10) { story.blend > 0.9 }, "the finger brought no older photo: \(story.blend)")
        try await picture()
        story.letsGo()
    }

    /// The first photo while it is pulled up, and when it stands; the next one's thread on its way into the dark, the photo behind it, and both at rest;
    /// of the others when they stand, and of the place that is found again how the years part.
    private static func times(of score: VoyageTaleScore) -> [Double] {
        var times: [Double] = []
        for (number, scene) in score.scenes.enumerated() {
            let stands = min(scene.stands + 1, (scene.stands + scene.leaves) / 2)
            switch scene.kind {
            case .calm where scene.isFirst: times += [1.1, 2.2, scene.stands + 4]
            case .calm where number == 1: times += [scene.from + 0.3, scene.caught + 0.35, stands]
            case .again: times += [scene.stands + 0.8, scene.stands + 2, scene.stands + VoyageTaleScore.meeting + 1]
            default: times.append(stands)
            }
        }
        return times
    }
}
#endif
