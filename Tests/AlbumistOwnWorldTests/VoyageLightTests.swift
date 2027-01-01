import Foundation
import Testing
@testable import AlbumistVoyage

/// How a photo is toned, how dark the page is behind its words, and which part of a photo is seen (A299).
@Suite("The light of the start page")
struct VoyageLightTests {
    /// A very small photo with that grey at each place, 0 to 255; `across` and `down` in shares.
    private func glance(_ grey: (_ across: Double, _ down: Double) -> Double) throws -> VoyageGlance {
        let (columns, rows) = (VoyageGlance.columns, VoyageGlance.rows)
        let picture = (0..<columns * rows).flatMap { point -> [UInt8] in
            let value = UInt8(min(max(grey((Double(point % columns) + 0.5) / Double(columns), (Double(point / columns) + 0.5) / Double(rows)), 0), 255))
            return [value, value, value, 255]
        }
        return try #require(VoyageGlance(of: picture))
    }

    private let words = VoyageScenes.pro.words

    // MARK: The photo's own light

    @Test("A bright photo is toned down further than a dark one, and both stay photos")
    func theTone() throws {
        let night = try glance { _, _ in 20 }.tone, day = try glance { _, _ in 150 }.tone, snow = try glance { _, _ in 250 }.tone
        #expect(night.bright > day.bright && day.bright > snow.bright && night.bright <= 0.96 && snow.bright >= 0.48)
        #expect(night.contrast < snow.contrast && [night, day, snow].allSatisfy { (1.1...1.221).contains($0.contrast) && $0.colour == 0.92 })
        // A point twice as bright stays the brighter one, and black stays black.
        #expect(day.light(SIMD3(0, 0, 0)) == 0 && day.light(SIMD3(0.4, 0.4, 0.4)) > 1.5 * day.light(SIMD3(0.2, 0.2, 0.2)))
        #expect(VoyageGlance(of: []) == nil && VoyageGlance(of: [UInt8](repeating: 9, count: 100)) == nil)
    }

    @Test("It finds the shore, straight or sloping; in a photo without one there is none")
    func theHorizon() throws {
        let sea = try glance { _, down in down < 0.45 ? 190 : 70 }.horizon
        let slope = try glance { across, down in down < 0.42 + 0.08 * across ? 190 : 70 }.horizon
        #expect(sea.count == 12 && sea.allSatisfy { abs($0 - 0.45) < 0.015 }, "\(sea)")
        #expect(slope.count == 12 && abs(slope[0] - 0.42) < 0.02 && abs(slope[11] - 0.50) < 0.02, "\(slope)")
        #expect(try glance { _, _ in 120 }.horizon.isEmpty && glance { _, down in 40 + 180 * down }.horizon.isEmpty, "a slow change is no shore")
        #expect(try glance { across, _ in across < 0.5 ? 30 : 200 }.horizon.isEmpty, "a wall is no shore")
    }

    @Test("Seen in another part of the photo the shore lies where it is there")
    func theHorizonElsewhere() {
        let line = [0.4, 0.5, 0.6], whole = SIMD4(0.0, 0, 1, 1), middle = SIMD4(0.25, 0.25, 0.5, 0.5)
        #expect(VoyageFound.horizon(line, of: whole, in: whole) == line && VoyageFound.horizon([], of: whole, in: middle).isEmpty)
        let seen = VoyageFound.horizon(line, of: whole, in: middle)
        // At a quarter, the half and three quarters of the width it is at .45, .5 and .55 of the height.
        for (one, other) in zip(seen, [0.4, 0.5, 0.6]) { #expect(abs(one - other) < 1e-9, "\(seen)") }
    }

    // MARK: Behind the words

    /// The light that is left at a place: the page's dark is mixed in as the screen shows light.
    private func left(_ light: Double, _ shade: VoyageShade, at y: Double) -> Double { pow((1 - shade.dark(at: y)) * pow(light, 1 / 2.2), 2.2) }

    /// How much lighter the letters are than what is behind them (WCAG). `solid`: of warm white letters (`VoyageLook.words`) so much is there.
    private func contrast(_ behind: Double, solid: Double = 1, letters: Double = 0.903) -> Double {
        let seen = pow(solid * pow(letters, 1 / 2.2) + (1 - solid) * pow(behind, 1 / 2.2), 2.2)
        return (seen + 0.05) / (behind + 0.05)
    }

    @Test("The name, the line and the button can be read on every photo, also on snow", arguments: [false, true])
    func theWordsCanBeRead(isStrong: Bool) throws {
        let photos: [(String, VoyageGlance)] = [
            ("night", try glance { _, _ in 15 }), ("day", try glance { _, _ in 170 }), ("snow", try glance { _, _ in 255 }),
            ("bright only behind the line", try glance { _, down in down > 0.80 && down < 0.87 ? 255 : 40 }),
            ("bright only at the foot", try glance { _, down in down > 0.87 ? 255 : 30 }),
            ("bright only above", try glance { _, down in down < 0.1 ? 255 : 30 })
        ]
        for plan in [VoyageScenes.pro, VoyageScenes.small, VoyageScenes.largest] {
            let words = plan.words
            for (name, glance) in photos {
                let shade = VoyageShade(for: glance, words: words, isStrong: isStrong)
                func behind(_ from: Double, _ until: Double) -> Double {
                    stride(from: from, through: until, by: 0.01).map { y in left(glance.light(from: y, until: y), shade, at: y) }.max() ?? 0
                }
                let title = contrast(behind(words.top, words.line.lowerBound)), clock = contrast(behind(0.02, 0.048), letters: 1)
                let line = contrast(behind(words.line.lowerBound, words.line.upperBound), solid: isStrong ? 1 : 0.88)
                #expect(title > (isStrong ? 6.9 : 4.45), "\(name): the name \(title) to 1")
                #expect(line > (isStrong ? 6.9 : 4.45), "\(name): the line \(line) to 1")
                #expect(clock > (isStrong ? 4.5 : 2.95), "\(name): the clock \(clock) to 1")
            }
        }
    }

    @Test("A dark photo keeps its own dark: no more than the draft has")
    func noDarkerThanNeeded() throws {
        let night = VoyageShade(for: try glance { _, _ in 15 }, words: words), snow = VoyageShade(for: try glance { _, _ in 255 }, words: words)
        let plain = VoyageShade()
        #expect(abs(night.darks.x - plain.darks.x) < 1e-9 && abs(night.darks.y - plain.darks.y) < 1e-9 && night.darks.z <= snow.darks.z)
        #expect(snow.darks.y > night.darks.y + 0.14)
        // In the photo's middle, where one looks, nothing lies on it.
        for shade in [night, snow] { #expect(shade.dark(at: 0.4) == 0 && shade.dark(at: 0.99) > shade.dark(at: 0.8)) }
        // Halfway to the next photo it is half the one and half the other.
        let between = night.mixed(with: snow, 0.5)
        #expect(abs(between.darks.y - (night.darks.y + snow.darks.y) / 2) < 1e-9)
        #expect(night.mixed(with: snow, 0) == night && night.mixed(with: night, 0.7) == night)
        #expect(VoyageShade.dark(for: 0.1, most: 0.2) == 0 && abs(pow(1 - VoyageShade.dark(for: 0.8, most: 0.2), 2.2) * 0.8 - 0.2) < 1e-9)
    }

    // MARK: What was found in a photo, as a page shows it

    @Test("People and faces lie on the page where they are seen; who is not on it does not count")
    func whoIsOnThePage() throws {
        // The page shows the photo's middle half. In it one face with its body, one person from behind; a third one stands outside of it.
        let people = [SIMD4(0.42, 0.28, 0.16, 0.5), SIMD4(0.60, 0.4, 0.08, 0.3), SIMD4(0.02, 0.4, 0.1, 0.3)]
        let found = VoyageFound(faces: [SIMD4(0.45, 0.30, 0.10, 0.08)], people: people)
        let view = found.view(SIMD4(0.25, 0, 0.5, 1), width: 400, height: 800, horizon: [0.5, 0.25], words: 120)
        #expect(view.people.count == 2 && view.horizon == [400, 200] && view.words == 120 && view.front == nil)
        let first = try #require(view.people.first), head = first.head
        #expect(head.holds(200, 272, air: 0) && !head.holds(60, 272, air: 0))
        #expect(view.people[1].body.holds(310, 440, air: 0), "\(view.people[1])")
    }

    @Test("A photo in landscape format shows the part where there is most to see")
    func whereThereIsMostToSee() throws {
        func map(_ isIn: (Int) -> Bool) -> VoyageFront.Full {
            VoyageFront.Full(columns: 60, rows: 4, part: (0..<240).map { isIn($0 % 60) ? 200 : 4 })
        }
        let right = try #require(VoyageFound.middle(of: map { $0 >= 44 && $0 < 54 }, wide: 0.35))
        #expect(right > 0.70 && right <= 0.825 + 1e-9)
        #expect(VoyageFound.middle(of: map { $0 >= 27 && $0 < 33 }, wide: 0.35) == nil, "it is in the middle already")
        #expect(VoyageFound.middle(of: map { _ in true }, wide: 0.35) == nil && VoyageFound.middle(of: map { _ in false }, wide: 1) == nil)
        #expect(VoyageFound.middle(of: .init(columns: 3, rows: 3, part: []), wide: 0.3) == nil)
    }

    @Test("A photo's picture holds what the page shows, a little beside it, and what the stage shows")
    func thePicture() {
        let page = SIMD4(0.3, 0.0, 0.4, 1), alone = VoyageFound.picture(page: page, spare: 0.1), stage = SIMD4(0.1, 0.2, 0.9, 0.6)
        #expect(abs(alone.x - 0.26) < 1e-9 && abs(alone.z - 0.48) < 1e-9 && alone.y == 0 && alone.w == 1)
        #expect(VoyageFound.picture(page: SIMD4(0, 0, 1, 1), spare: 0.1) == SIMD4(0, 0, 1, 1), "there is no more beside it")
        let both = VoyageFound.picture(page: page, spare: 0.1, stage: stage)
        #expect(both.x == 0.1 && abs(both.x + both.z - 1) < 1e-9 && both.y == 0 && both.w == 1)
        let part = VoyageFound(picture: both).part(page)
        #expect(abs(part.x - 0.2 / 0.9) < 1e-9 && abs(part.z - 0.4 / 0.9) < 1e-9)
    }

    // MARK: On the chip

    @Test("The chip gets a photo's place, part, light and edges as they are")
    func theChipsNumbers() {
        var shot = VoyagePicture.Shot(photo: "1", place: SIMD4(10, 20, 200, 300), tone: VoyageTone())
        (shot.light, shot.soft, shot.solid) = (0.4, 0.5, 0.9)
        let values = VoyageLightValues(shot, on: SilkScreen(width: 402, height: 874, scale: 3, isWide: true), wide: 1_200)
        #expect(values.screen.x == 1_206 && values.screen.y == 2_622 && values.place == SIMD4(30, 60, 600, 900) && values.look.x == 0.4 && values.look.w == 0.9)
        // Drawn half as large as the picture is: one halving softer.
        #expect(abs(values.look.z - 1.5) < 1e-5)
        let shade = VoyageShadeValues(VoyageShade(), on: SilkScreen(width: 402, height: 874, scale: 3, isWide: true))
        #expect(shade.screen.w == 1 && shade.heights == SIMD4(0.15, 0.57, 0.71, 0) && shade.darks == SIMD4(0.34, 0.34, 0.62, 0))
    }
}
