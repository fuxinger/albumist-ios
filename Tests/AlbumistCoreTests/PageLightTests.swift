import Foundation
import Testing
@testable import AlbumistCore

/// The dark mode's light (draft „Licht aus den Fotos“): it has the photo's colour, never olive; it is brightest at the photo
/// and ends in the calm ground; it never outshines a dark photo; every word on it stays readable, on any photo.
@Suite("Page light")
struct PageLightTests {
    typealias Tint = PhotoTintTests

    static func light(_ image: [UInt8], width: Int = 24, height: Int = 24, _ edge: PageLight.Edge = .bottom) throws -> PageLight {
        try #require(PageLight.edge(edge, rgba: image, width: width, height: height, columns: 40, rows: 60))
    }

    static func plain(_ color: SRGB) -> [UInt8] { Tint.image(color, width: 24, height: 24) }

    /// The mean of a row, in Oklab.
    static func row(_ row: Int, of light: PageLight) -> OKLab {
        let labs = (0..<light.width).map { OKLab(light.color(column: $0, row: row)) }
        let count = Double(labs.count)
        return OKLab(lightness: labs.reduce(0) { $0 + $1.lightness } / count, a: labs.reduce(0) { $0 + $1.a } / count,
                     b: labs.reduce(0) { $0 + $1.b } / count)
    }

    static func hue(_ lab: OKLab) -> Double {
        let angle = atan2(lab.b, lab.a) / .pi * 180
        return angle < 0 ? angle + 360 : angle
    }

    @Test func itHasThePhotosColour() throws {
        for (name, color, hues) in [("red gate", Tint.red, 20.0...45), ("blue sky", SRGB(red: 0.35, green: 0.60, blue: 0.95), 240.0...275),
                                    ("green meadow", SRGB(red: 0.35, green: 0.60, blue: 0.20), 130.0...165)] {
            let hue = Self.hue(Self.row(0, of: try Self.light(Self.plain(color))))
            #expect(hues.contains(hue), "\(name): \(hue)")
        }
    }

    /// Dark yellow and brown are what looks dirty on a dark page (blind review of 23.12.2026, M1).
    @Test func itIsNeverOlive() throws {
        for red in stride(from: 0.1, through: 1, by: 0.15) {
            for green in stride(from: 0.1, through: 1, by: 0.15) {
                for blue in stride(from: 0.0, through: 1, by: 0.2) {
                    let first = Self.row(0, of: try Self.light(Self.plain(SRGB(red: red, green: green, blue: blue))))
                    guard first.chroma > 0.02 else { continue }
                    #expect(!(70..<128).contains(Self.hue(first)), "\(red) \(green) \(blue) shines olive: \(Self.hue(first))")
                }
            }
        }
    }

    @Test func aPhotoWithoutAColourShinesSilver() throws {
        for grey in [0.2, 0.5, 0.9] {
            let first = Self.row(0, of: try Self.light(Self.plain(SRGB(red: grey, green: grey, blue: grey))))
            #expect(first.chroma < 0.02, "\(grey): \(first.chroma)")
        }
        // Snow above a strip of pale grass.
        let snow = Tint.image([(SRGB(red: 0.86, green: 0.86, blue: 0.87), 20), (SRGB(red: 0.66, green: 0.64, blue: 0.55), 4)], width: 24)
        #expect(Self.row(0, of: try Self.light(snow, .top)).chroma < 0.02)
    }

    /// Each edge shines in the colour of its own half: a blue sky above, a red gate below.
    @Test func eachEdgeHasItsOwnHalf() throws {
        let photo = Tint.image([(SRGB(red: 0.35, green: 0.60, blue: 0.95), 12), (Tint.red, 12)], width: 24)
        #expect((240...275).contains(Self.hue(Self.row(0, of: try Self.light(photo, .top)))))
        #expect((20...45).contains(Self.hue(Self.row(0, of: try Self.light(photo, .bottom)))))
        // A half without a colour takes the other's.
        let half = Tint.image([(SRGB(red: 0.5, green: 0.5, blue: 0.5), 12), (Tint.red, 12)], width: 24)
        #expect((20...45).contains(Self.hue(Self.row(0, of: try Self.light(half, .top)))))
    }

    /// Brightest at the photo, darker with every row, and the calm ground at the end: no edge, no stripe wider than the noise.
    @Test func itFadesIntoTheGround() throws {
        for (name, color) in Tint.colourful {
            let light = try Self.light(Self.plain(color))
            let rows = (0..<light.height).map { Self.row($0, of: light).lightness }
            for (above, below) in zip(rows, rows.dropFirst()) { #expect(below < above + 0.004, "\(name): lighter further away") }
            for column in 0..<light.width {
                let end = light.color(column: column, row: light.height - 1), ground = PageLight.ground
                let gap = max(abs(end.red - ground.red), abs(end.green - ground.green), abs(end.blue - ground.blue))
                #expect(gap < 1.6 / 255, "\(name): \(end)")
            }
        }
    }

    /// A dark photo keeps the dark around it (blind review of 24.12.2026, M2).
    @Test func itNeverOutshinesThePhoto() throws {
        for level in stride(from: 0.0, through: 0.3, by: 0.05) {
            let color = SRGB(red: level, green: level * 0.5, blue: level * 0.4)
            #expect(Self.row(0, of: try Self.light(Self.plain(color))).lightness < OKLab(color).lightness + 0.1, "\(level)")
        }
    }

    /// Every word keeps 4.5:1 on any photo's light: from `wordsBegin` on in the primary colour and `Theme.secondaryText`, from
    /// `notesBegin` on in `Theme.noteText` and the accent too; the page's sign, which begins earlier, with the ground half under
    /// it (`ProposalDetailView.pill`). 400 photos of random blocks and the brightest ones there are.
    @Test func everyWordOnItStaysReadable() throws {
        var random = SystemSeed(state: 20_261_224)
        var photos = [Self.plain(SRGB(red: 1, green: 1, blue: 1)), Self.plain(SRGB(red: 1, green: 1, blue: 0)),
                      Self.plain(SRGB(red: 0, green: 1, blue: 1)), Self.plain(SRGB(red: 1, green: 0.8, blue: 0.8))]
        for _ in 0..<400 {
            photos.append(Tint.image((0..<4).map { _ in (SRGB(red: random.next(), green: random.next(), blue: random.next()), 6) }, width: 24))
        }
        var secondary = 21.0, note = 21.0, accent = 21.0, sign = 21.0
        for photo in photos {
            for edge in [PageLight.Edge.top, .bottom] {
                let light = try #require(PageLight.edge(edge, rgba: photo, width: 24, height: 24, columns: 6, rows: 151))
                for row in 0..<100 {
                    let distance = Double(row) * PageLight.reach / 150
                    guard distance >= PageLight.wordsBegin else { continue }
                    for column in 0..<light.width {
                        let ground = light.color(column: column, row: row)
                        secondary = min(secondary, Contrast.ratio(PageLight.secondaryText, ground))
                        sign = min(sign, Contrast.ratio(ThemeColors.accentDark, Contrast.over(PageLight.ground, opacity: 0.55, on: ground)))
                        guard distance >= PageLight.notesBegin else { continue }
                        note = min(note, Contrast.ratio(ThemeColors.noteTextDark, ground))
                        accent = min(accent, Contrast.ratio(ThemeColors.accentDark, ground))
                    }
                }
            }
        }
        #expect(secondary >= PageLight.textContrast, "secondary text \(secondary)")
        #expect(note >= PageLight.textContrast, "note text \(note)")
        #expect(accent >= PageLight.textContrast, "accent \(accent)")
        #expect(sign >= PageLight.textContrast, "sign \(sign)")
    }

    /// The start page's sheet has the light of the photo's part above its foot.
    @Test func theStagesLookShines() throws {
        let bytes = Tint.image([(SRGB(red: 0.35, green: 0.60, blue: 0.95), 15), (Tint.red, 15)], width: 24)
        let look = try #require(TravelStageShade.Look(columns: 24, rows: 30, bytes: bytes))
        #expect(look.shine == PageLight.edge(.bottom, rgba: bytes, width: 24, height: 30))
        #expect((20...45).contains(Self.hue(Self.row(0, of: try #require(look.shine)))))
    }

    /// As UI test 3 reads it from its screenshot beside the facts line: each channel at most 80 there, on any photo.
    @Test func itIsDeepBesideTheFacts() throws {
        for color in [SRGB(red: 1, green: 1, blue: 1), SRGB(red: 1, green: 0.5, blue: 0.4), SRGB(red: 0.6, green: 0.9, blue: 1), Tint.red] {
            let light = try #require(PageLight.edge(.bottom, rgba: Self.plain(color), width: 24, height: 24, columns: 12, rows: 61))
            for column in 0..<light.width {
                let ground = light.color(column: column, row: 12)
                #expect([ground.red, ground.green, ground.blue].allSatisfy { $0 * 255 <= 80 }, "\(color): \(ground)")
            }
        }
    }

    /// Small enough to be kept for every cover a visit shows (`PhotoTints`).
    @Test func itIsSmall() throws {
        let light = try #require(PageLight.edge(.top, rgba: Self.plain(Tint.red), width: 24, height: 24))
        #expect(light.rgba.count == light.width * light.height * 4 && light.rgba.count <= 3_000)
        #expect(light.rgba.indices.filter { $0 % 4 == 3 }.allSatisfy { light.rgba[$0] == 255 })
    }

    @Test func itIsTheSameEveryTime() throws {
        #expect(try Self.light(Self.plain(Tint.red)) == Self.light(Self.plain(Tint.red)))
    }

    @Test func bytesThatAreNoPhotoGiveNone() {
        #expect(PageLight.edge(.top, rgba: [], width: 24, height: 24) == nil)
        #expect(PageLight.edge(.top, rgba: [1, 2, 3, 255], width: 1, height: 1) == nil)
        #expect(PageLight.edge(.top, rgba: Self.plain(Tint.red), width: 24, height: 25) == nil)
    }

    /// The same numbers in every run.
    struct SystemSeed {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(UInt64(1) << 53)
        }
    }
}
