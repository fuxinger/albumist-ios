import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The words, the ground and the photo of a trip's picture (A68).
struct TripPictureWordsTests {
    // MARK: The small line

    @Test func theSmallLineGetsShorterUntilItFits() {
        let when = ["September 2025", "Sept. 2025", "2025"]
        func kicker(_ room: Int, _ country: String? = "Italien") -> String { TripPictureWords.kicker(country: country, when: when) { $0.count <= room } }
        #expect(kicker(40) == "Italien · September 2025")
        #expect(kicker(23) == "Italien · Sept. 2025")
        #expect(kicker(15) == "Italien · 2025")
        #expect(kicker(40, nil) == "September 2025")
        // A country with a very long name gives way to the time.
        #expect(kicker(30, "St. Vincent und die Grenadinen Inseln") == "September 2025")
        // Nothing fits: the shortest.
        #expect(kicker(1) == "2025")
        #expect(TripPictureWords.kicker(country: "Italien", when: []) { _ in true } == "Italien")
        #expect(TripPictureWords.kicker(country: nil, when: []) { _ in true }.isEmpty)
    }

    @Test func aCountryInTheNameIsNotSaidTwice() {
        #expect(TripPictureWords.says("Rundreise durch Italien", "Italien"))
        #expect(TripPictureWords.says("ITALIEN 2025", "Italien"))
        #expect(TripPictureWords.says("Italien, Süden", "Italien"))
        #expect(!TripPictureWords.says("Toskana", "Italien"))
        // A part of another word is not the country.
        #expect(!TripPictureWords.says("Omana Beach", "Oman"))
        #expect(TripPictureWords.says("Omana Beach, Oman", "Oman"))
    }

    // MARK: The name

    static func width(_ text: String, _ size: Double) -> Double { Double(text.count) * size * 0.45 }

    static func title(_ name: String, divisions: @escaping (String) -> [String.Index] = { _ in [] }) -> TripPictureWords.Title {
        TripPictureWords.title(name, room: 357, width: width, divisions: divisions)
    }

    @Test func theNameIsAsLargeAsItFits() {
        #expect(Self.title("Toskana") == .init(lines: ["Toskana"], size: 48))
        #expect(Self.title("Italienische Seen") == .init(lines: ["Italienische Seen"], size: 40))
        #expect(Self.title("Eine Woche in Lissabon") == .init(lines: ["Eine Woche in Lissabon"], size: 34))
        // Two lines of about the same length, not one full and one word.
        #expect(Self.title("Mit dem Zug quer durch Europa") == .init(lines: ["Mit dem Zug quer", "durch Europa"], size: 34))
        #expect(Self.title("  Toskana \n im Herbst ") == .init(lines: ["Toskana im Herbst"], size: 40))
    }

    @Test func aLongWordIsDividedAndAtLastCut() {
        let word = "Donaudampfschifffahrtsgesellschaftsreise"
        let divided = Self.title(word) { word in [word.index(word.startIndex, offsetBy: 5), word.index(word.startIndex, offsetBy: 21)] }
        #expect(divided.lines == ["Donaudampfschifffahrt-", "sgesellschaftsreise"])
        #expect(divided.size == 34)
        // Nobody knows where to divide it: cut, never wider than the picture.
        let cut = Self.title(word)
        #expect(cut.lines.count == 1 && cut.lines[0].hasSuffix("…") && cut.size == 28)
        let long = Self.title(String(repeating: "Eine sehr lange Reise ", count: 9))
        #expect(long.lines.count == 2 && long.lines[1].hasSuffix("…"))
        for title in [divided, cut, long, Self.title("Aber \(word)")] {
            #expect(title.lines.allSatisfy { Self.width($0, title.size) <= 357 }, "\(title.lines)")
        }
        #expect(Self.title("").lines == [""])
    }

    // MARK: The ground

    static func pixels(_ red: UInt8, _ green: UInt8, _ blue: UInt8, _ count: Int = 64) -> [UInt8] {
        (0..<count).flatMap { _ in [red, green, blue, 255] }
    }

    @Test func theGroundIsDarkAndHasThePhotosTone() {
        let warm = TripPictureGround(rgba: Self.pixels(210, 120, 60)), cold = TripPictureGround(rgba: Self.pixels(40, 110, 200))
        #expect(warm.red > warm.blue)
        #expect(cold.blue > cold.red)
        for ground in [warm, cold, TripPictureGround(rgba: Self.pixels(255, 255, 255)), TripPictureGround(rgba: Self.pixels(0, 0, 0))] {
            let light = TripPictureGround.hls(ground.red, ground.green, ground.blue)
            #expect(abs(light.lightness - TripPictureGround.lightness) < 0.001)
            #expect(light.saturation <= TripPictureGround.saturation + 0.001)
        }
        // A small strong colour counts more than much grey.
        let mixed = TripPictureGround(rgba: Self.pixels(128, 128, 128, 48) + Self.pixels(220, 60, 30, 16))
        #expect(mixed.red > mixed.blue * 1.3)
        #expect(TripPictureGround(rgba: []) == .night)
    }

    /// The small line stands at 4.5 to 1 or more over a photo that is white everywhere, whatever the name's height and the photo's tone.
    @Test func theSmallLineIsReadableOnAWhitePhoto() {
        // Finished numbers: the Mac's compiler gave up on the products (run 52875008300, Z838).
        let titles: [Double] = [50.88, 42.4, 72.08, 29.68, 59.36]
        for title in titles {
            // Its top lies 110 points under the veil's.
            let opacity = TripPictureGround.opacity(110, title: title)
            for hue in stride(from: 0.0, to: 1, by: 0.05) {
                let ground = TripPictureGround.colour(hue: hue, lightness: TripPictureGround.lightness, saturation: TripPictureGround.saturation)
                #expect(ground.contrastOverWhite(opacity: opacity) >= 4.5, "\(hue)")
            }
            #expect(TripPictureGround.opacity(title + 144, title: title) == 1)
            #expect(TripPictureGround.opacity(0, title: title) == 0)
        }
        #expect(abs(TripPictureGround.contrast(TripPictureGround(red: 1, green: 1, blue: 1), TripPictureGround(red: 0, green: 0, blue: 0)) - 21) < 0.01)
    }

    // MARK: The photo

    static let frame = TripPictureLayout.photoHeight(hasDrawing: true), title = 48 * 1.06

    @Test func thePhotoFillsItsFrame() {
        #expect(Self.frame == 384)
        #expect(TripPictureLayout.photoHeight(hasDrawing: false) == 472)
        for aspect in [0.2, 0.5625, 0.75, 1, 1.0547, 1.333, 1.778, 4, .nan, 0] {
            let photo = TripPicturePhoto(aspect: aspect, frame: Self.frame, title: Self.title)
            for part in [photo, photo.moved(x: 5_000, y: 5_000), photo.moved(x: -5_000, y: -5_000)] {
                #expect(part.x <= 0 && part.x + part.width >= 405 - 0.001, "\(aspect)")
                #expect(part.y <= 0 && part.y + part.height >= 384 - 0.001, "\(aspect)")
            }
        }
        // Along the side that has more than the frame shows.
        let upright = TripPicturePhoto(aspect: 0.75, frame: Self.frame, title: Self.title)
        #expect(upright.canMoveUpAndDown && !upright.canMoveSideways)
        #expect(upright.moved(x: 30, y: 10).y == upright.y + 10)
        #expect(TripPicturePhoto(aspect: 1.5, frame: Self.frame, title: Self.title).canMoveSideways)
    }

    /// A face low in an upright photo moves up, over the words; one high up comes down as far as the photo reaches.
    @Test func facesStayOverTheWords() {
        let low = TripPicturePhoto(aspect: 0.75, faces: [FilmNormalizedRect(x: 0.4, y: 0.55, width: 0.15, height: 0.11)], frame: Self.frame, title: Self.title)
        #expect(low.facesClear)
        let top = 0.55 * low.height + low.y
        #expect(top > 55 && top + 0.11 * low.height < 225, "\(top)")
        let high = TripPicturePhoto(aspect: 0.75, faces: [FilmNormalizedRect(x: 0.4, y: 0.02, width: 0.15, height: 0.11)], frame: Self.frame, title: Self.title)
        #expect(high.y == 0)
        #expect(high.facesClear)
        // At the very bottom the photo has nothing under them to pull up: not suggested first.
        let bottom = TripPicturePhoto(aspect: 0.75, faces: [FilmNormalizedRect(x: 0.4, y: 0.88, width: 0.15, height: 0.11)],
                                     frame: Self.frame, title: Self.title)
        #expect(!bottom.facesClear)
        // A face that fills the photo does not fit over the words.
        let huge = TripPicturePhoto(aspect: 0.75, faces: [FilmNormalizedRect(x: 0.1, y: 0.2, width: 0.8, height: 0.6)],
                                    frame: Self.frame, title: Self.title)
        #expect(!huge.facesClear)
    }

    /// Two people at both ends of a wide photo: the larger face is on the picture, and the photo is not one to suggest first.
    @Test func whereNotAllFacesFitTheLargestDoes() {
        let photo = TripPicturePhoto(aspect: 3, faces: [FilmNormalizedRect(x: 0.02, y: 0.4, width: 0.04, height: 0.12),
                                                         FilmNormalizedRect(x: 0.9, y: 0.4, width: 0.05, height: 0.15)],
                                     frame: Self.frame, title: Self.title)
        #expect(!photo.facesClear)
        let left = 0.9 * photo.width + photo.x
        #expect(left >= 0 && left + 0.05 * photo.width <= 405)
    }

    @Test func withoutAFaceItShowsWhatTheEyeSees() {
        let photo = TripPicturePhoto(aspect: 0.75, focus: FilmNormalizedRect(x: 0.4, y: 0.5, width: 0.2, height: 0.2), frame: Self.frame, title: Self.title)
        #expect(abs(0.6 * photo.height + photo.y - 150) < 6 || photo.y == Self.frame - photo.height)
        #expect(photo.facesClear)
    }
}
