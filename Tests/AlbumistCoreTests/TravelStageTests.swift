import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// The start page's stage (A204): its height, what scrolling does to it, and that the words on its photo can be read whatever the
/// photo is like.
@Suite("The start page's stage")
struct TravelStageTests {
    // MARK: Its measures

    @Test("As high as in the accepted draft, on every iPhone in between, and never higher than the photo")
    func heights() {
        func height(_ width: Double, _ screen: Double, largest: Bool = false) -> Double {
            TravelStage.height(screen: screen, photo: width * 499.5 / 400, largest: largest)
        }
        #expect(height(402, 874) == 502 && height(375, 667) == 412)
        // At the largest text 555 points of words, button and tab bar stand under it, on every iPhone that has them.
        for (width, screen) in [(375.0, 667.0), (375, 812), (390, 844), (402, 874), (440, 956)] {
            let made = height(width, screen, largest: true)
            #expect(made >= 112 && made <= 300 && screen - made >= 555, "\(screen): \(made)")
        }
        #expect(height(402, 874, largest: true) == 300 && height(375, 667, largest: true) == 112)
        // iPhone 17e, 16, Air, 18 Pro Max.
        for (width, screen) in [(390.0, 844.0), (393, 852), (420, 912), (440, 956), (375, 812), (430, 932)] {
            let made = height(width, screen)
            #expect(made <= width * 499.5 / 400 && made > screen * 0.55 && made < screen * 0.6, "\(screen): \(made)")
            // The sheet shows its title, the first trips' photos and their names above the tab bar.
            #expect(screen - made + TravelStage.overlap > 66 + (width - 32) * 0.54 + 31 + 83, "\(screen): \(made)")
        }
        #expect(TravelStage.height(screen: 0, photo: 500) == 0 && TravelStage.height(screen: .nan, photo: 1) == 0)
        #expect(TravelStage.nameSize(screen: 402).largest == 60 && TravelStage.nameSize(screen: 375).largest == 54)
    }

    /// Fuchs 24.12.2026, Build 119: „Oder ist sie zu zentriert. Eher links unten“. Without a film the name hung over the empty place of the button,
    /// and stood four points further in than "Deine Reisen" under it.
    @Test("Without a film the name stands at the photo's foot beside the arrow, on the page's own margin")
    func theNameWithoutAFilm() throws {
        let theme = try AppSource.read("App/Albumist/DesignSystem/Theme.swift")
        #expect(theme.contains("static let l: CGFloat = 16") && TravelStage.side == 16, "the page's margin and the stage's")
        // The system font: capitals 0.705, what hangs under the line 0.241 of its size.
        for size in [44.0, 54, 60] {
            let capitals = size * 0.705, descender = size * 0.241, drop = TravelStage.drop(arrow: 50, capitals: capitals, descender: descender)
            // The name's line lies as far over the arrow's foot as its capitals leave to the arrow's height, on both sides the same.
            let line = descender - drop
            #expect(abs(line - (50 - capitals) / 2) < 0.001, "\(size): \(line)")
            #expect(TravelStage.foot - drop + descender < 40, "\(size): the name hangs \(TravelStage.foot - drop + descender) over the sheet")
            #expect(TravelStage.foot - drop > 8, "\(size): a letter that goes under the line meets the sheet")
        }
        #expect(TravelStage.drop(arrow: 50, capitals: 20, descender: 6) == 0)
        #expect(TravelStage.roomBesideArrow(screen: 402, arrow: 50) == 304 && TravelStage.roomBesideArrow(screen: 60, arrow: 50) == 0)
    }

    /// Each new size asks for the photos anew: the last digit of a layout pass is none (UI run 51527758400).
    @Test("The same screen is the same however it was added up, on every pixel of both kinds of screen")
    func measuredWithoutNoise() {
        for (noisy, clean) in [(402.00000000000006, 402.0), (874, 874), (116.00000000000001, 116), (66.00000000000001, 66)] {
            #expect(TravelStage.measured(noisy) == clean)
        }
        for scale in [2.0, 3] {
            for pixel in 0..<2700 {
                let length = Double(pixel) / scale
                #expect(abs(TravelStage.measured(length) - length) < 1e-9)
                #expect(TravelStage.measured(length.nextUp) == TravelStage.measured(length.nextDown), "\(pixel) at \(scale)")
            }
        }
        #expect(TravelStage.measured(71.66666666666669) == TravelStage.measured(71.66666666666663))
    }

    @Test("Scrolled, the photo goes along more slowly, the words go before the clock, then the page has its title")
    func scrolling() {
        let rest = TravelStage.scrolled(0, stage: 502)
        #expect(rest == TravelStage.Scrolled(photoUp: 0, photoGrows: 1, words: 1, isMoving: false, showsBar: false))
        #expect(TravelStage.scrolled(100, stage: 502).photoUp == 42 && TravelStage.scrolled(100, stage: 502).words == 1)
        #expect(TravelStage.scrolled(400, stage: 502).words == 0 && TravelStage.scrolled(400, stage: 502).showsBar)
        #expect(!TravelStage.scrolled(350, stage: 502).showsBar && TravelStage.scrolled(30, stage: 502).isMoving)
        // Pulled down it covers what opens above it.
        let pulled = TravelStage.scrolled(-60, stage: 502)
        #expect(abs(pulled.photoGrows * 502 - 562) < 1e-9 && pulled.photoUp == 0 && pulled.words == 1 && !pulled.isMoving)
        #expect(TravelStage.scrolled(.nan, stage: 502) == rest)
        // The words are gone before they reach the clock: their upper edge stands at 294 on the 18 Pro, the bar's foot at 116.
        for way in stride(from: 0.0, through: 500, by: 5) where 294 - way < 0 { #expect(TravelStage.scrolled(way, stage: 502).words < 0.2) }
    }

    @Test("Once a day")
    func onceADay() {
        #expect(TravelStage.moves(last: nil, today: 9_000) && TravelStage.moves(last: 8_999, today: 9_000))
        #expect(!TravelStage.moves(last: 9_000, today: 9_000))
        #expect(TravelStage.moves(last: 9_001, today: 9_000), "the clock was set back, or the iPhone flew west: once more, then not again")
    }

    // MARK: The shade

    static let pro = TravelStageShade.Words(width: 402, height: 502, top: 294, lineFoot: 318, lineEnd: 312, nameFoot: 382, nameEnd: 256)
    static let small = TravelStageShade.Words(width: 375, height: 412, top: 204, lineFoot: 228, lineEnd: 300, nameFoot: 286, nameEnd: 355)

    static func look(_ color: (Double, Double) -> SIMD3<Double>, columns: Int = 50, rows: Int = 62) throws -> TravelStageShade.Look {
        var bytes: [UInt8] = []
        for y in 0..<rows {
            for x in 0..<columns {
                let c = color((Double(x) + 0.5) / Double(columns), (Double(y) + 0.5) / Double(rows))
                bytes += [c.x, c.y, c.z].map { UInt8((min(max($0, 0), 1) * 255).rounded()) } + [255]
            }
        }
        return try #require(TravelStageShade.Look(columns: columns, rows: rows, bytes: bytes))
    }

    /// The worst contrast white words have in their two areas, under the shade as it is drawn.
    static func worst(_ shade: TravelStageShade, _ look: TravelStageShade.Look, _ words: TravelStageShade.Words,
                      _ light: PhotoLight = .standard) -> (line: Double, name: Double) {
        func least(_ from: Double, _ to: Double, _ end: Double) -> Double {
            look.points(in: .init(x: 20 / words.width...end / words.width, y: from / words.height...to / words.height))
                .map { shade.contrast(over: TravelStageShade.lit($0.color, light), at: $0.y) }.min() ?? 0
        }
        return (least(words.top, words.lineFoot, words.lineEnd), least(words.lineFoot, words.nameFoot, words.nameEnd))
    }

    static let photos: [(name: String, color: @Sendable (Double, Double) -> SIMD3<Double>)] = [
        ("white", { _, _ in SIMD3(repeating: 1) }),
        ("black", { _, _ in .zero }),
        ("snow under a blue sky", { _, y in y < 0.4 ? SIMD3(0.5, 0.7, 0.95) : SIMD3(0.97, 0.98, 1) }),
        ("a yellow field", { _, y in y < 0.45 ? SIMD3(0.8, 0.85, 0.9) : SIMD3(0.95, 0.85, 0.3) }),
        ("dark wood with one lamp", { x, y in hypot(x - 0.4, y - 0.6) < 0.05 ? SIMD3(1, 0.95, 0.8) : SIMD3(0.1, 0.12, 0.08) }),
        ("bright and dark stripes", { x, _ in Int(x * 24).isMultiple(of: 2) ? SIMD3(repeating: 0.95) : SIMD3(repeating: 0.1) }),
        ("red", { _, _ in SIMD3(1, 0, 0) }), ("green", { _, _ in SIMD3(0.2, 1, 0.2) }), ("grey", { _, _ in SIMD3(repeating: 0.5) }),
    ]

    @Test("The line reads 4.5:1 and the name 3:1 on every photo and iPhone, 7:1 and 4.5:1 with Increase Contrast")
    func reads() throws {
        for photo in Self.photos {
            let look = try Self.look(photo.color)
            for words in [Self.pro, Self.small] {
                let plain = TravelStageShade(look, words: words, increased: false), more = TravelStageShade(look, words: words, increased: true)
                let reads = Self.worst(plain, look, words), clear = Self.worst(more, look, words)
                #expect(reads.line >= 4.5 && reads.name >= 3, "\(photo.name), \(words.width): \(reads)")
                #expect(clear.line >= 7 && clear.name >= 4.5, "\(photo.name), \(words.width): \(clear)")
                #expect(zip(plain.stops, more.stops).allSatisfy { $0.opacity <= $1.opacity + 1e-9 })
            }
        }
    }

    /// HDR (A194): the photo's light may be twice as bright as white, and the words read on it as before.
    @Test("The words read on a photo in its own light too, and nothing changes where it has none")
    func readsInItsLight() throws {
        let light = PhotoLight.most(at: .underWords)
        for photo in Self.photos {
            let look = try Self.look(photo.color)
            for words in [Self.pro, Self.small] {
                let plain = TravelStageShade(look, words: words, increased: false), lit = TravelStageShade(look, words: words, increased: false, light: light)
                let reads = Self.worst(lit, look, words, light)
                #expect(reads.line >= 4.5 && reads.name >= 3, "\(photo.name), \(words.width): \(reads)")
                #expect(plain == TravelStageShade(look, words: words, increased: false, light: .standard) && lit.tint == plain.tint)
                #expect(lit.hasDarkSigns == plain.hasDarkSigns && lit.veil >= plain.veil, "\(photo.name): the clock changes its colour")
                #expect(zip(plain.stops, lit.stops).allSatisfy { $0.opacity <= $1.opacity + 1e-9 && $1.opacity <= 0.96 })
            }
        }
        let snow = try Self.look { _, _ in SIMD3(repeating: 1) }
        #expect(Self.worst(TravelStageShade(snow, words: Self.pro, increased: false), snow, Self.pro, light).line < 4.5, "the ordinary shade would not do")
    }

    /// A stage without a photo is no grey fog: its own ground needs little more than the least shade, and the words read on it, also over the
    /// colours of a pale preview.
    @Test("The ground without a photo is deep enough for white words, and never black")
    func theGroundWithoutAPhoto() throws {
        let pale = [SIMD3(0.95, 0.93, 0.88), SIMD3(0.9, 0.95, 1), SIMD3(0.98, 0.9, 0.8), SIMD3<Double>(repeating: 1)]
        for (preview, isDark) in [([], false), ([], true), (pale, false), ([SIMD3(repeating: .nan)], true)] as [([SIMD3<Double>], Bool)] {
            let ground = TravelStageGround(preview: preview, isDark: isDark), look = try #require(ground.look)
            #expect(ground.corners.count == 4 && (preview == pale) == (ground.corners == pale) && ground.corners.allSatisfy { $0.max() > 0.15 })
            for words in [Self.pro, Self.small] {
                for increased in [false, true] {
                    let shade = TravelStageShade(look, words: words, increased: increased), reads = Self.worst(shade, look, words)
                    #expect(reads.line >= (increased ? 7 : 4.5) && reads.name >= (increased ? 4.5 : 3), "\(preview.count) \(isDark) \(words.width): \(reads)")
                    if preview.isEmpty, !increased { #expect(shade.stops.allSatisfy { $0.opacity < 0.62 }, "\(isDark): \(shade.stops.map(\.opacity))") }
                }
            }
        }
    }

    @Test("It is no darker than the words need, begins clear above them, and gets darker toward the photo's foot")
    func noDarkerThanNeeded() throws {
        let white = try Self.look { _, _ in SIMD3(repeating: 1) }, dark = try Self.look { _, _ in SIMD3(0.12, 0.1, 0.08) }
        let over = TravelStageShade(white, words: Self.pro, increased: false), calm = TravelStageShade(dark, words: Self.pro, increased: false)
        #expect(Self.worst(over, white, Self.pro).line < 5.2)
        #expect(calm.stops.allSatisfy { $0.opacity < 0.35 })
        for shade in [over, calm] {
            #expect(shade.stops.first?.opacity == 0 && shade.stops.last?.location == 1)
            #expect(abs((shade.stops.first?.location ?? 0) * 502 - (294 - TravelStageShade.rise)) < 0.01)
            #expect(zip(shade.stops, shade.stops.dropFirst()).allSatisfy { $0.location <= $1.location && $0.opacity <= $1.opacity && $1.opacity <= 0.96 })
            #expect(shade.tint.max() < 0.2)
        }
        // A colour of the photo, not black: over the lake it is a dark teal.
        let lake = TravelStageShade(try Self.look { _, _ in SIMD3(0.15, 0.5, 0.5) }, words: Self.pro, increased: false).tint
        #expect(lake.y > lake.x * 2 && lake.z > lake.x * 2)
    }

    /// Words higher on the photo (two lines of a long name, larger text) take the shade up with them.
    @Test("The shade goes up with the words, however high they stand")
    func followsTheWords() throws {
        let look = try Self.look { _, _ in SIMD3(repeating: 0.96) }
        for top in stride(from: 20.0, through: 380, by: 20) {
            let words = TravelStageShade.Words(width: 402, height: 502, top: top, lineFoot: top + 24, lineEnd: 380, nameFoot: top + 90, nameEnd: 380)
            let shade = TravelStageShade(look, words: words, increased: false), reads = Self.worst(shade, look, words)
            #expect(reads.line >= 4.5 && reads.name >= 3, "\(top): \(reads)")
            #expect(shade.stops.allSatisfy { (0...1).contains($0.location) })
        }
        // Not measured yet, or nonsense: as on the 18 Pro, never no shade.
        let words = TravelStageShade.Words(width: 402, height: 502, top: .nan, lineFoot: 0, lineEnd: 0, nameFoot: 0, nameEnd: 0)
        #expect(Self.worst(TravelStageShade(look, words: words, increased: false), look, Self.pro).line >= 4.5)
        #expect(TravelStageShade.Look(columns: 3, rows: 3, bytes: [1]) == nil)
    }

    @Test("The clock and the gear are dark before a light sky and white before a dark one, with only as much veil as they need")
    func signs() throws {
        func shade(_ sky: Double, _ clouds: Double? = nil) throws -> TravelStageShade {
            TravelStageShade(try Self.look { x, y in y > 0.4 ? SIMD3(repeating: 0.3) : SIMD3(repeating: Int(x * 20).isMultiple(of: 2) ? sky : clouds ?? sky) },
                             words: Self.pro, increased: false)
        }
        let bright = try shade(0.95), night = try shade(0.08), middle = try shade(0.5)
        #expect(bright.hasDarkSigns && bright.veil == 0)
        #expect(!night.hasDarkSigns && !middle.hasDarkSigns && night.veil == 0.2)
        // A light sky with dark branches: dark signs on a light veil, or white ones on a dark one, never none.
        #expect(try shade(0.9, 0.2).veil > 0.2)
        for sky in stride(from: 0.0, through: 1, by: 0.05) {
            let made = try shade(sky), end = made.hasDarkSigns ? 1.0 : 0, behind = TravelStageShade.luminance(SIMD3(repeating: sky + (end - sky) * made.veil))
            let contrast = made.hasDarkSigns ? (behind + 0.05) / 0.05 : 1.05 / (behind + 0.05)
            #expect(contrast >= 3 && made.veil <= 0.6, "\(sky): \(contrast), \(made.veil)")
        }
    }
}
