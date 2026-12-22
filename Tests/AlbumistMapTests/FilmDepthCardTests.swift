import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Where a photo with depth stands and how its layers move (`FilmDepthStage`, `FilmDepthLayers`).
@Suite("Trip film: the photo with depth, its subject before the place's name")
struct FilmDepthCardTests {
    typealias Scene = FilmCutoutTests.Scene
    static let screens: [(width: Double, height: Double, controls: Double)] = [(402, 874, 122), (375, 667, 82), (440, 956, 124), (320, 568, 80)]
    /// „Siena“ and „Florenz“ in New York's semibold, about.
    static let siena = FilmDepthStage.Words(letters: 5, width: 2.35), florenz = FilmDepthStage.Words(letters: 7, width: 3.3)

    static func stage(_ cut: FilmCutout, _ screen: (width: Double, height: Double, controls: Double), words: FilmDepthStage.Words? = siena) -> FilmDepthStage {
        FilmDepthStage(cutout: cut, focus: (0.5, 0.45), screen: (screen.width, screen.height), controls: screen.controls, words: words)
    }

    static func layers(_ stage: FilmDepthStage, _ cut: FilmCutout, card: PhotoPair.Rect? = nil, _ moment: FilmDepthLayers.Moment) -> FilmDepthLayers {
        FilmDepthLayers(stage: stage, aspect: Double(cut.width) / Double(cut.height), focus: (0.5, 0.45), card: card ?? stage.card, moment: moment)
    }

    @Test("The towers come out of the card, never at its sides, and the name stands behind them where every letter can be read", arguments: 0..<4)
    func standsBehind(screen: Int) throws {
        let screen = Self.screens[screen], cut = try #require(Scene().cutout()), stage = Self.stage(cut, screen)
        #expect(stage.pop >= FilmDepthStage.smallestPop && stage.pop <= 46 * screen.height / 874 + 0.01 && stage.card.height > 0.27 * screen.height)
        let peak = (cut.skyline(0.3) - stage.window.y) / stage.window.height * stage.card.height
        #expect(abs(peak + stage.pop) < 4, "the towers begin \(-peak) points over the card, not \(stage.pop)")
        let name = try #require(stage.name)
        #expect(name.behind && name.shade == 0 || name.shade <= FilmDepthStage.darkest)
        #expect(name.frame.y >= screen.controls && name.frame.width <= stage.card.width && abs(name.frame.midX - screen.width / 2) < 0.01)
        for alone in stride(from: 0.0, through: 1, by: 0.1) {
            let layer = Self.layers(stage, cut, .init(grown: 1, alone: alone)).subject
            let letters = (0..<5).map { letter in
                let from = name.frame.x + name.frame.width * Double(letter) / 5, to = from + name.frame.width / 5
                func along(_ x: Double) -> Double { (x - stage.card.x - layer.x) / layer.width }
                func down(_ y: Double) -> Double { (y - stage.card.y - layer.y) / layer.height }
                return cut.covered(x: along(from)...along(to), y: down(name.frame.y)...down(name.frame.maxY))
            }
            #expect((letters.max() ?? 1) <= 0.75 && letters.reduce(0, +) / 5 <= 0.36, "at \(alone): \(letters)")
        }
        // Above the card where there is no photo to stand behind: free of the buttons and of the card.
        let above = try #require(FilmDepthStage.nameAbove(Self.florenz, screen: (screen.width, screen.height), controls: screen.controls))
        #expect(!above.behind && above.frame.y > screen.controls && above.frame.maxY < FilmDepthStage.room((screen.width, screen.height)).y)
        #expect(above.frame.x >= FilmDepthStage.room((screen.width, screen.height)).x - 0.01)
    }

    @Test("Where the subject would end in the air at the card's side it stays inside, and in fog and snow no name stands in the sky")
    func staysInside() throws {
        let side = try #require(Scene(towers: [0.05]).cutout())
        let light = try #require(Scene(sky: [0.8, 0.84, 0.92], house: [0.2, 0.2, 0.2], towers: []).cutout())
        #expect(Self.stage(side, Self.screens[0]).pop == 0 && Self.stage(side, Self.screens[0]).window.y == 0)
        #expect(Self.stage(light, Self.screens[0]).name == nil)
        // A long name has no room behind anything.
        #expect(Self.stage(try #require(Scene().cutout()), Self.screens[0], words: .init(letters: 19, width: 9)).name == nil)
        #expect(FilmDepthStage.nameAbove(.init(letters: 40, width: 20), screen: (402, 874), controls: 122) == nil)
        // The darker sky lets the letters stand out three times as light.
        for value in stride(from: 0.05, through: 0.9, by: 0.05) {
            let left = value * pow(1 - FilmDepthStage.shade(value), 2.2)
            #expect(0.95 / (left + 0.05) > 2.99, "at \(value)")
        }
    }

    @Test("A wide photo shows the part with its subject, not what the photo's upper edge cuts off")
    func wide() throws {
        let cut = try #require(Scene(width: 1_200, height: 800, tower: 0, roof: 0.4, wide: 0.12, towers: [0.94]).cutout(judged: false))
        let stage = Self.stage(cut, Self.screens[0], words: nil)
        #expect(stage.window.maxX < 0.89 && stage.window.width < 0.7 && stage.name == nil)
        #expect(abs(stage.card.width / stage.card.height - 1) < 0.02)
    }

    @Test("No edge of a layer ever comes into the card, from its place to the fan, and nothing jumps", arguments: [true, false])
    func coversTheCard(upright: Bool) throws {
        let cut = try #require(Scene(width: upright ? 600 : 1_000, height: upright ? 900 : 700).cutout()), stage = Self.stage(cut, Self.screens[0])
        let fan = PhotoPair.Rect(x: 30, y: 150, width: 200, height: 260)
        var before: (now: FilmDepthLayers, card: PhotoPair.Rect)?
        for step in 0...240 {
            let t = Double(step) / 60, grown = FlightPace.smootherstep(t / 0.6), spread = FlightPace.smootherstep((t - 3.4) / 0.48)
            let small = PhotoPair.Rect(x: 184, y: 500, width: 34, height: 34)
            let card = fan.toward(stage.card.toward(small, share: grown), share: spread)
            let now = Self.layers(stage, cut, card: card, .init(grown: grown, alone: t / 3.9, spread: spread, scale: 1.02))
            for layer in [now.ground, now.subject] {
                let covers = layer.x <= 0.01 && layer.y <= 0.01 && layer.maxX >= card.width - 0.01 && layer.maxY >= card.height - 0.01
                #expect(covers, "at \(t) s: \(layer) in \(card)")
            }
            if let before {
                let moved = abs(now.subject.x + card.x - before.now.subject.x - before.card.x) + abs(now.subject.width - before.now.subject.width)
                #expect(moved < 45 && abs(now.pop - before.now.pop) < 11, "\(moved) points in a frame at \(t)")
            }
            before = (now, card)
        }
        // In the fan it is the photo again: both layers on each other, cut as every other print, nothing over the edge.
        let last = Self.layers(stage, cut, card: fan, .init(grown: 1, alone: 1, spread: 1))
        let height = max(fan.height, fan.width * Double(cut.height) / Double(cut.width))
        #expect(last.ground == last.subject && last.pop == 0 && abs(last.ground.height - height) < 0.01)
        // While it is alone the subject goes forward and across what is behind it.
        let first = Self.layers(stage, cut, .init(grown: 1, alone: 0)), end = Self.layers(stage, cut, .init(grown: 1, alone: 1))
        #expect(end.subject.width > first.subject.width * 1.05 && end.ground.width < first.ground.width)
        #expect(end.subject.midX - first.subject.midX > 8 && end.ground.midX - first.ground.midX < -5)
    }
}
