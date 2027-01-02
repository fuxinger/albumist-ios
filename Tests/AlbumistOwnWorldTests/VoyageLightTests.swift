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
        #expect(VoyageFound.line(line, of: whole, in: whole) == line && VoyageFound.line([], of: whole, in: middle).isEmpty)
        let seen = VoyageFound.line(line, of: whole, in: middle)
        // At a quarter, the half and three quarters of the width it is at .45, .5 and .55 of the height.
        for (one, other) in zip(seen, [0.4, 0.5, 0.6]) { #expect(abs(one - other) < 1e-9, "\(seen)") }
    }

    /// Roofs, leaves, stones: light and dark side by side.
    private func things(_ across: Double, _ down: Double) -> Double { (Int(across * 48) + Int(down * 120)).isMultiple(of: 2) ? 60 : 140 }

    @Test("It finds where the sky ends: over roofs, over a tower that stands before it, and behind a cloud")
    func theSky() throws {
        func sky(_ isSky: @escaping (Double, Double) -> Double?) throws -> [Double] { try glance { isSky($0, $1) ?? self.things($0, $1) }.sky }
        let roofs = try sky { _, down in down < 0.4 ? 210 - 60 * down : nil }
        #expect(roofs.count == 12 && roofs.allSatisfy { abs($0 - 0.4) < 0.035 }, "\(roofs)")
        let tower = try sky { across, down in down < 0.5 && !(abs(across - 0.5) < 0.13 && down > 0.2) ? 200 : nil }
        #expect(abs(tower[5] - 0.2) < 0.035 && abs(tower[6] - 0.2) < 0.035 && abs(tower[1] - 0.5) < 0.035 && abs(tower[10] - 0.5) < 0.035, "\(tower)")
        // A cloud is bright and frayed, and over and under it the sky is the same.
        let cloud = try sky { across, down in
            guard down < 0.5 else { return nil }
            return down > 0.18 && down < 0.28 ? 225 + 30 * sin(across * 150) * cos(down * 300) : 120
        }
        #expect(cloud.allSatisfy { abs($0 - 0.5) < 0.035 }, "\(cloud)")
        // What hangs into the photo from above, clouds or leaves, is no end either: there the thread threw a shadow on the sky beside the pagoda.
        let leaves = try sky { across, down in down < 0.5 && !(down < 0.08 && across > 0.3) ? 190 : nil }
        #expect(leaves.allSatisfy { abs($0 - 0.5) < 0.035 }, "\(leaves)")
        // A wall from the top to the foot has none; where nothing stands there is only sky.
        #expect(try sky { _, _ in nil }.allSatisfy { $0 == 0 } && sky { _, _ in 130 }.allSatisfy { $0 == 1 })
    }

    @Test("No shadow on the sky, one right beside the thread on the ground, a far faint one before a house")
    func theShadow() {
        let front = VoyageFront(columns: 66, rows: 143, part: (0..<66 * 143).map { $0 % 66 > 40 && $0 / 66 > 20 ? 255 : 0 })
        let view = VoyagePath.View(width: 402, height: 874, people: [], front: front, horizon: [437, 437], sky: [420, 420])
        func under(_ y: Double, _ xs: ClosedRange<Double>, isFree: Bool = false) -> [SilkPoint] {
            let step = (xs.upperBound - xs.lowerBound) / 100
            return VoyageUnder.shaded((0...100).map { SilkPoint(x: xs.lowerBound + step * Double($0), y: y, width: 5) }, in: view, isFree: isFree)
        }
        #expect(under(200, 10...200).allSatisfy { $0.casts < 0.01 })
        let ground = under(640, 10...200), house = under(300, 290...395), end = under(640, 10...200, isFree: true)
        #expect(ground.allSatisfy { $0.casts > 0.99 && $0.lifted < 0.01 } && house.allSatisfy { $0.casts > 0.95 && $0.lifted > 1.0 })
        let (near, far) = (ground[50].under, house[50].under)
        #expect(near.beside < far.beside && near.soft < far.soft && near.much > far.much)
        #expect(end[100].lifted > 1.0 && end[20].lifted < 0.01, "the free end rises from the ground")
        // Beside a tower there is sky down to the ground, and no shadow.
        var tower = view
        tower.front = nil
        tower.sky = [420, 420, 420, 160, 160, 160, 420, 420, 420, 420]
        let past = VoyageUnder.shaded((0...200).map { SilkPoint(x: 2 * Double($0), y: 330, width: 5) }, in: tower)
        #expect(past.filter { $0.x < 80 || $0.x > 275 }.allSatisfy { $0.casts < 0.02 } && past[88].casts > 0.7, "\(past.map(\.casts))")
        // Parts it fills only in part end in between: no shadow on the sky beside it there either (the picture of New York had one).
        tower.sky = [481, 481, 459, 444, 306, 248, 146, 146, 284, 452, 473, 477]
        #expect(VoyageUnder.shaded((0...200).map { SilkPoint(x: 2 * Double($0), y: 330, width: 5) }, in: tower)
            .filter { $0.x > 272 }.allSatisfy { $0.casts < 0.02 })
        // Cut out along the sky, the photo itself says where it ends.
        tower.front = VoyageFront(columns: 66, rows: 143, part: (0..<66 * 143).map { abs($0 % 66 - 33) < 6 && $0 / 66 > 20 ? 255 : 0 }, isGround: true)
        let cut = VoyageUnder.shaded((0...200).map { SilkPoint(x: 2 * Double($0), y: 330, width: 5) }, in: tower)
        #expect(cut.filter { abs($0.x - 204) > 42 }.allSatisfy { $0.casts < 0.02 } && cut[102].casts > 0.7, "\(cut.map(\.casts))")
        // Behind the house it throws none on the sky beside it.
        let behind = (0...100).map { SilkPoint(x: 150 + 2 * Double($0), y: 300, width: 5, hidden: 1) }
        #expect(VoyageUnder.shaded(behind, in: view).filter { $0.x < 245 }.allSatisfy { $0.casts < 0.02 })
        // Over from the one to the other it goes softly.
        let over = VoyageUnder.shaded((0...200).map { SilkPoint(x: 150, y: 300 + 2 * Double($0), width: 5) }, in: view)
        #expect(zip(over, over.dropFirst()).allSatisfy { abs($0.casts - $1.casts) < 0.16 && abs($0.lifted - $1.lifted) < 0.3 })
        for (number, point) in under(200, 10...200).enumerated() {
            #expect(abs(point.x - 10 - 1.9 * Double(number)) < 1e-9 && point.y == 200 && point.width == 5, "only the shadow is new")
        }
    }

    @Test("None of its light comes through whoever stands in front of it, only a little past their edge")
    func noLightThroughAFace() {
        // From 250 on somebody stands there, up to the page's side.
        let front = VoyageFront(columns: 66, rows: 143, part: (0..<66 * 143).map { $0 % 66 > 40 ? 255 : 0 })
        let view = VoyagePath.View(width: 402, height: 874, people: [], front: front)
        func light(hidden: Double) -> [Double] {
            let points = (0...100).map { SilkPoint(x: 200 + 2 * Double($0), y: 500, width: 5, hidden: hidden) }
            return SilkWay(points: VoyageUnder.shaded(points, in: view)).shining(SilkGlow())
        }
        let behind = light(hidden: 1)
        #expect(behind.prefix(18).allSatisfy { $0 == 1 } && behind.dropFirst(34).allSatisfy { $0 < 0.01 }, "\(behind)")
        #expect(behind[25] > 0.5 && zip(behind, behind.dropFirst()).allSatisfy { $0 >= $1 && $0 - $1 < 0.4 }, "it goes softly: \(behind[16...36])")
        #expect(light(hidden: 0).allSatisfy { $0 == 1 }, "before them it shines as always")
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
                // On the button there is a breath of light more; with Increase Contrast it is made of night.
                let (veil, of) = isStrong ? (0.86, 0.067) : ((VoyageVeil.light.top + VoyageVeil.light.foot) / 2, 0.98)
                let film = contrast(pow(veil * of + (1 - veil) * pow(behind(words.line.upperBound + 0.02, words.foot), 1 / 2.2), 2.2))
                #expect(film > (isStrong ? 6.9 : 4.45), "\(name): the button \(film) to 1")
                #expect(title > (isStrong ? 6.9 : 4.45), "\(name): the name \(title) to 1")
                #expect(line > (isStrong ? 6.9 : 4.45), "\(name): the line \(line) to 1")
                #expect(clock > (isStrong ? 4.5 : 2.95), "\(name): the clock \(clock) to 1")
            }
        }
    }

    @Test("A name that reaches below its line stands higher: between its „p“ and the date is as much room as the draft leaves")
    func liftedNames() {
        // How deep the draft's letters reach, in shares of their size: „Japan“ .266, „Rom“ and „Island“ nearly nowhere.
        for (size, date) in [(92.0, 19.0), (76, 19), (62, 19), (50, 19), (80, 19)] {
            let depth = 0.266 * size, capitals = VoyagePlan.under + (VoyageScenes.pro.line - 0.705 * date) / 2, lift = VoyagePlan.lift(depth: depth)
            #expect(capitals + lift - depth > 9 && capitals + lift - depth < 12, "\(size): \(capitals + lift - depth) points")
            #expect(lift < 12, "it stays by the date")
        }
        #expect(VoyagePlan.lift(depth: 1.4) == 0 && VoyagePlan.lift(depth: 0) == 0)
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
        let view = found.view(SIMD4(0.25, 0, 0.5, 1), width: 400, height: 800, lines: (horizon: [0.5, 0.25], sky: [0.4, 0.2]), words: 120)
        #expect(view.people.count == 2 && view.horizon == [400, 200] && view.sky == [320, 160] && view.words == 120 && view.front == nil)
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
        // On the floor there is only the dark under it, over the page its light covers what lies there.
        let above = VoyageLightValues(shot, on: SilkScreen(width: 402, height: 874, scale: 3), wide: 1_200, isAbove: true)
        #expect(values.covers == SIMD4(1, 0, 0, 0) && above.covers == SIMD4(1, 1, 0, 0))
        // Drawn half as large as the picture is: one halving softer.
        #expect(abs(values.look.z - 1.5) < 1e-5)
        let shade = VoyageShadeValues(VoyageShade(), on: SilkScreen(width: 402, height: 874, scale: 3, isWide: true))
        #expect(shade.screen.w == 1 && shade.heights == SIMD4(0.15, 0.57, 0.71, 0) && shade.darks == SIMD4(0.34, 0.34, 0.62, 0))
    }
}
