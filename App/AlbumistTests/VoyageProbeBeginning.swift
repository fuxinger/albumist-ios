#if ALBUMIST_OWNER
import QuartzCore
import simd
import SwiftUI
import Testing
import UIKit
import AlbumistCore
@testable import Albumist

/// The first opening as a Mac shows it, once in the Mac proof (`FilmProofGate`): its words, the photos, the place it comes back to, and the start page
/// at its end, without a jump.
extension ScreenImageTests {
    @Test(.enabled(if: FilmProofGate.isOn))
    func theFirstOpening() async throws { try await VoyageProbe.beginning(.usual) }

    @Test(.enabled(if: FilmProofGate.isOn))
    func theFirstOpeningInTheLargestText() async throws { try await VoyageProbe.beginning(.largest) }
}

extension VoyageProbe {
    /// The made-up trips with photos the analysis likes, and one place of the oldest trip seen again on a later one.
    private static func model(in folder: URL) throws -> AppModel {
        let model = try PassportFixture.modelOfTrips(in: folder), trips = model.voyageTrips
        let first = try #require(trips.first), later = try #require(trips.dropFirst(trips.count * 2 / 3).first)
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
        let model = try model(in: folder), stalls = VoyageStalls()
        VoyageSwitch.shared.beginsAgain()
        let window = try open(VoyageRoot(photos: FreePhotos(), front: front(.contrast)), model, look)
        defer {
            stalls.ends()
            VoyageSwitch.shared.beginningWasSeen()
            window.isHidden = true
            window.rootViewController = nil
            try? FileManager.default.removeItem(at: folder)
        }
        func picture(_ name: String) async throws {
            let shown = try await shot(window)
            AtlasRenderingTests.emit("voyage-\(name)-\(look.rawValue)-\(Int(window.bounds.width))", shown.jpegData(compressionQuality: 0.6))
        }
        try #require(await until(20) { VoyageStory.playing != nil }, "the opening does not begin: \(known(window))")
        let story = try #require(VoyageStory.playing), from = CACurrentMediaTime()
        #expect(object("voyage.beginning.skip", in: window) != nil, "no way out: \(known(window))")
        #expect(object("voyage.film", in: window) == nil, "the start page is spoken under it")
        for time in [2.4, 4.2, 6.5] {
            #expect(await until(30) { story.time >= time || story.phase != .words })
            try await picture("opening\(Int(time * 10))")
        }
        try #require(await until(60) { story.score != nil }, "no photos came: \(story.pictures.keys.sorted())")
        let score = try #require(story.score)
        print("VOYAGE_FACT the opening's photos were ready after \(CACurrentMediaTime() - from) s: \(story.pictures.count) photos")
        print("VOYAGE_FACT the opening: \(score.scenes.map { "\($0.kind) \($0.photo.id) \(String(format: "%.1f", $0.from))" })")
        #expect(score.again != nil && score.scenes.count > 5)
        var number = 0
        for time in times(of: score) {
            number += 1
            story.goes(to: time)
            try? await Task.sleep(for: .milliseconds(120))
            try await picture("photo\(number < 10 ? "0" : "")\(number)")
        }
        try await touches(story, score, width: Double(window.bounds.width)) { try await picture("touched") }
        for share in [0.3, 0.7, 0.97] {
            story.goes(to: score.grows + (score.arrives - score.grows) * share)
            try await picture("grows\(Int(share * 100))")
        }
        let last = thread(in: window)
        try #require(await until(20) { VoyageStory.playing == nil }, "it does not end")
        try #require(await until(10) { object("voyage.film", in: window) != nil }, "no start page after it: \(known(window))")
        try? await Task.sleep(for: .seconds(1.5))
        try await picture("after")
        goesOn(from: last, in: window, look)
        #expect(!VoyageSwitch.shared.beginningIsDue)
        print("VOYAGE_FACT \(look) the opening: \(UserDefaults.standard.string(forKey: VoyageStory.paceKey) ?? "no numbers")")
    }

    /// How far the start page's thread lies from the line of before, at its farthest point on the screen.
    private static func goesOn(from last: [SIMD2<Double>], in window: UIWindow, _ look: VoyageLookOf) {
        let moved = thread(in: window).filter { (0...Double(window.bounds.width)).contains($0.x) }
            .map { point in last.map { simd_distance($0, point) }.min() ?? .infinity }.max() ?? .infinity
        print("VOYAGE_FACT \(look) from the opening's last picture to the start page the thread moved \(moved) points")
        #expect(moved < 8, "the thread jumps when the start page comes")
    }

    /// The points of the topmost thread.
    private static func thread(in window: UIWindow) -> [SIMD2<Double>] {
        ScreenTree.views(in: window, of: SilkView.self).first { $0.window != nil }?.strands.first?.way.points.map { SIMD2($0.x, $0.y) } ?? []
    }

    /// A finger on the two photos of one place brings the older one back.
    private static func touches(_ story: VoyageStory, _ score: VoyageTaleScore, width: Double, picture: () async throws -> Void) async throws {
        guard let again = score.again else { return }
        story.goes(to: again.stands + 0.3)
        story.touches(width * 0.3)
        try? await Task.sleep(for: .seconds(1))
        try await picture()
        #expect(story.blend > 0.5, "the finger brought no older photo: \(story.blend)")
        story.letsGo()
    }

    /// In the middle of the first change, of every photo one has time for, and of a few that hurry.
    private static func times(of score: VoyageTaleScore) -> [Double] {
        let hurried = score.scenes.filter { $0.kind == .quick }, some = [hurried.first, hurried.dropFirst(hurried.count / 2).first].compactMap { $0 }
        let calm = score.scenes.filter { $0.kind != .quick }
        return ([1.1] + calm.map { min($0.stands + 1, $0.until - 0.5) } + some.flatMap { [($0.from + $0.stands) / 2, ($0.stands + $0.until) / 2] }).sorted()
    }
}
#endif
