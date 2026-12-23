import Foundation
import Testing
@testable import AlbumistCore

/// Which photo shows how much of its own light (E30-140, A194), and that the app's words and signs read on it.
@Suite("Photos in their own light")
struct PhotoLightTests {
    static let places: [PhotoPlace] = [.photoView, .lifted, .pageCover, .cover(width: 343), .cover(width: 56), .underWords,
                                       .thumbnail(side: 134), .thumbnail(side: 80), .covered]

    @Test func theWholeLightOnlyWhereThePhotoIsWhatTheScreenIsAbout() {
        #expect(Self.places.map { PhotoLight.shown(at: $0, .init()) }
                == [.full, .full, .full, .softened, .standard, .softened, .softened, .standard, .standard])
    }

    @Test func lowPowerAndHeatTurnEveryPhotoDown() {
        for place in Self.places {
            for contrast in [false, true] {
                #expect(PhotoLight.shown(at: place, .init(increasedContrast: contrast, lowPower: true)) == .standard, "\(place)")
                #expect(PhotoLight.shown(at: place, .init(increasedContrast: contrast, hot: true)) == .standard, "\(place)")
            }
        }
    }

    /// „Kontrast erhöhen“ is about words: where they stand on the photo it is ordinary, elsewhere it keeps its light.
    @Test func increaseContrastTurnsDownOnlyPhotosUnderWords() {
        for place in Self.places {
            let plain = PhotoLight.shown(at: place, .init()), increased = PhotoLight.shown(at: place, .init(increasedContrast: true))
            #expect(increased == (place == .underWords ? .standard : plain), "\(place)")
        }
    }

    /// Photos is asked for an HDR picture only where it would show now: never on an iPhone without an HDR screen (iPhone
    /// SE), nor in the low power mode; once that is off, the place asks after all.
    @Test func photosIsAskedForHDROnlyWhereItWouldShow() {
        for place in Self.places {
            let bright = PhotoLight.most(at: place) != .standard
            #expect(PhotoLight.asksForHDR(at: place, .init(), screenHeadroom: 8) == bright, "\(place)")
            #expect(!PhotoLight.asksForHDR(at: place, .init(lowPower: true), screenHeadroom: 8), "\(place)")
            for none in [1, 0, -1, Double.nan] {
                #expect(!PhotoLight.asksForHDR(at: place, .init(), screenHeadroom: none), "\(place) on a screen of \(none)")
            }
        }
    }

    /// A grid with three photos a row is bright, one with five a row is not; both on every iPhone.
    @Test func gridsWithFewPhotosARowAreBright() {
        for width in [375.0, 402, 440] {
            #expect(PhotoLight.most(at: .thumbnail(side: width / 3)) == .softened)
            #expect(PhotoLight.most(at: .thumbnail(side: width / 5)) == .standard)
        }
        #expect(PhotoLight.most(at: .thumbnail(side: .nan)) == .standard)
    }

    /// The HDR picture lies over the ordinary one only when nobody sees a change but its light.
    @Test func onlyTheSamePhotoAsSharpMayCover() {
        func size(_ width: Double, _ height: Double) -> PixelSize { PixelSize(width: width, height: height) }
        let tile = size(402, 402), screen = size(2412, 4800)
        // As large as asked, larger, and one that Photos rounded.
        #expect(PhotoLight.mayCover(size(536, 402), ordinary: size(536, 402), at: tile, fills: true))
        #expect(PhotoLight.mayCover(size(1024, 768), ordinary: size(536, 402), at: tile, fills: true))
        #expect(PhotoLight.mayCover(size(537, 402), ordinary: size(400, 300), at: tile, fills: true))
        #expect(PhotoLight.mayCover(size(4020, 402), ordinary: size(2990, 300), at: tile, fills: true))
        // Only a small preview: blurrier than the ordinary one that shows. A small photo is what it is.
        #expect(!PhotoLight.mayCover(size(160, 120), ordinary: size(536, 402), at: tile, fills: true))
        #expect(!PhotoLight.mayCover(size(1024, 768), ordinary: size(2412, 1809), at: screen, fills: false))
        #expect(PhotoLight.mayCover(size(800, 600), ordinary: size(800, 600), at: screen, fills: false))
        // Cut or turned in Photos in between: another shape.
        #expect(!PhotoLight.mayCover(size(402, 402), ordinary: size(536, 402), at: tile, fills: true))
        #expect(!PhotoLight.mayCover(size(402, 536), ordinary: size(536, 402), at: tile, fills: true))
        for none in [size(0, 0), size(.nan, 10)] {
            #expect(!PhotoLight.mayCover(none, ordinary: tile, at: tile, fills: true))
            #expect(!PhotoLight.mayCover(tile, ordinary: none, at: tile, fills: true))
            #expect(!PhotoLight.mayCover(tile, ordinary: tile, at: none, fills: true))
        }
    }

    /// Photos first; the file only for a photo Photos has no light for, and only where one photo fills the screen. A tile that
    /// found nothing does not keep the photo view from looking into the file, and nothing is looked at twice.
    @Test func theFileComesOnlyAfterPhotosAndOnlyForLargePhotos() {
        let large: [PhotoPlace] = [.photoView, .lifted, .pageCover]
        for place in large { #expect(PhotoLight.readsFile(at: place), "\(place)") }
        for place in [PhotoPlace.cover(width: 360), .underWords, .thumbnail(side: 130), .covered] { #expect(!PhotoLight.readsFile(at: place), "\(place)") }
        var known = KnownPhotoLight(limit: 2)
        #expect(known.way(to: "a", readsFile: true) == .photos && known.way(to: "a", readsFile: false) == .photos)
        known.found(nothingFor: "a", sawFile: false)
        #expect(known.way(to: "a", readsFile: false) == .nowhere && known.way(to: "a", readsFile: true) == .file)
        known.found(nothingFor: "a", sawFile: true)
        known.found(nothingFor: "a", sawFile: false)
        #expect(known.way(to: "a", readsFile: true) == .nowhere, "the file is looked at once")
        #expect(known.way(to: "a, edited", readsFile: true) == .photos)
        known.found(nothingFor: "b", sawFile: true)
        known.found(nothingFor: "c", sawFile: true)
        #expect(known.way(to: "a", readsFile: true) == .photos && known.way(to: "c", readsFile: true) == .nowhere, "full: starts over")
        known.forget()
        #expect(known.way(to: "c", readsFile: true) == .photos)
    }

    /// A photo read from its file is decoded as large as it is drawn, whatever its shape, and never larger than it is.
    @Test func theFileIsDecodedAsLargeAsItIsDrawn() {
        func side(_ photo: PixelSize, _ target: PixelSize, _ fills: Bool) -> Int { PhotoLight.longSide(of: photo, at: target, fills: fills) }
        let wide = PixelSize(width: 4032, height: 3024), tall = PixelSize(width: 3024, height: 4032)
        #expect(side(wide, PixelSize(width: 402, height: 402), true) == 536)
        #expect(side(tall, PixelSize(width: 402, height: 402), true) == 536)
        #expect(side(wide, PixelSize(width: 2412, height: 4800), false) == 2412)
        #expect(side(tall, PixelSize(width: 2412, height: 4800), false) == 3216)
        #expect(side(PixelSize(width: 16_000, height: 3_000), PixelSize(width: 402, height: 402), true) == 2144)
        #expect(side(PixelSize(width: 640, height: 480), PixelSize(width: 2412, height: 4800), false) == 640)
        #expect(side(wide, PixelSize(width: 0, height: 0), true) == 1 && side(PixelSize(width: .nan, height: 1), wide, true) == 1)
        for (photo, target) in [(wide, PixelSize(width: 1110, height: 832)), (tall, PixelSize(width: 1110, height: 832))] {
            let long = Double(side(photo, target, true)), scale = long / 4032
            #expect(PhotoLight.mayCover(PixelSize(width: photo.width * scale, height: photo.height * scale), ordinary: target, at: target, fills: true)
                    || photo.width < photo.height, "\(photo)")
        }
    }

    /// Black over the brightest photo of a level leaves it as dark as the same black over an ordinary white photo did, so
    /// white words keep their contrast. Worked out in the screen's own colours, as `Contrast.over` lays colours over each other.
    @Test func theVeilHoldsOnABrightPhoto() {
        for level in PhotoLight.allCases {
            let brightest = Contrast.encoded(level.headroom)
            for opacity in [0.3, 0.45, 0.62, 0.68, 0.8] {
                let ordinary = 1 - opacity, bright = brightest * (1 - level.veil(opacity))
                #expect(abs(ordinary - bright) < 0.000_1, "\(level) \(opacity)")
                #expect(level.veil(opacity) >= opacity && level.veil(opacity) < 1)
            }
            #expect(level.veil(0) == 0 && abs(level.veil(1) - 1) < 0.000_1)
        }
        #expect(PhotoLight.standard.veil(0.68) == 0.68)
        #expect(abs(PhotoLight.softened.veil(0.68) - 0.764) < 0.001)
        #expect(abs(PhotoLight.full.veil(0.62) - 0.845) < 0.001)
    }

    /// Without it the veil of the start page's big trip falls short on a bright photo: the reason for the darker one.
    @Test func theOrdinaryVeilWouldFallShort() {
        func contrast(_ opacity: Double, on level: PhotoLight) -> Double {
            let golden = SRGB(red: 1, green: 0.80, blue: 0.52)
            return (Contrast.luminance(golden) + 0.05) / (Contrast.linear(Contrast.encoded(level.headroom) * (1 - opacity)) + 0.05)
        }
        #expect(contrast(0.68, on: .standard) >= 4.5)
        #expect(contrast(0.68, on: .softened) < 4.5)
        #expect(contrast(PhotoLight.softened.veil(0.68), on: .softened) >= 4.5)
    }

    @Test func theReportCountsPicturesNeverPhotos() {
        var tally = PhotoLightTally()
        #expect(tally.lines(headroom: 1, now: .standard) == ["photo light: screen without HDR, now standard, turned down 0 times"])
        tally.loaded(.photoView, bright: true, fromFile: true, milliseconds: 100, bytes: 40 * 1024)
        tally.loaded(.photoView, bright: false, fromFile: true, milliseconds: 50, bytes: 20 * 1024)
        tally.loaded(.thumbnail, bright: false, milliseconds: -1, bytes: 0)
        tally.turned(to: .standard)
        tally.turned(to: .full)
        #expect(tally.lines(headroom: 8, now: .full) == [
            "photo light: screen up to 8.0 x white, now full, turned down 1 times",
            "photo light photo view: 2 loaded, 1 HDR (1 from the file), 75 ms each, slowest 100 ms, 40 kB each HDR",
            "photo light thumbnails: 1 loaded, 0 HDR (0 from the file), 0 ms each, slowest 0 ms, 0 kB each HDR",
        ])
    }
}
