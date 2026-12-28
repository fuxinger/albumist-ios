import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

extension SplitMix64: RandomNumberGenerator {}

/// Which stretch of the user's own videos a stop may play (Fuchs 23.12.2026: „Am besten Geräusche die direkt an dem Punkt“): never a voice.
@Suite("Trip film: the user's own recordings")
struct FilmOwnSoundTests {
    typealias Window = FilmOwnSound.Window

    /// Windows of one second, one every half second, as the app asks Apple's analysis for them.
    static func windows(_ seconds: Double, loudness: Double = -38, peak: Double = -20,
                        heard: (Double) -> [String: Double]? = { _ in ["wind": 0.4] }) -> [Window] {
        stride(from: 0, through: seconds - 1, by: 0.5).map { Window(start: $0, seconds: 1, loudness: loudness, peak: peak, heard: heard($0)) }
    }

    static func stretch(_ windows: [Window], length: Double, wanted: Double = 8) -> FilmOwnSound.Stretch? {
        FilmOwnSound.stretch(in: windows, length: length, wanted: wanted, level: FilmSoundScore.ownLevel)
    }

    @Test("A stretch without voices is taken, as long as the scene and brought to the scene's level")
    func plain() throws {
        let stretch = try #require(Self.stretch(Self.windows(20), length: 20))
        #expect(stretch.seconds == 8 && abs(stretch.gain - 7) < 0.01)
        #expect(Self.stretch([], length: 20) == nil)
    }

    @Test("Speech falls away with a margin before and after it")
    func speech() throws {
        let talk = Self.windows(20) { $0 >= 6 && $0 < 9 ? ["speech": 0.9] : ["water": 0.5] }
        let stretch = try #require(Self.stretch(talk, length: 20))
        #expect(stretch.start >= 9.5 || stretch.start + stretch.seconds <= 6, "\(stretch)")
        #expect(Self.stretch(Self.windows(20) { _ in ["speech": 0.13] }, length: 20) == nil, "even a voice the analysis is unsure of")
        #expect(Self.stretch(Self.windows(20) { $0.truncatingRemainder(dividingBy: 2) == 0 ? ["laughter": 0.6] : [:] }, length: 20) == nil)
    }

    @Test("What was not listened to is not played", arguments: ["speech", "children_shouting", "singing", "music", "wind_noise_microphone", "siren"])
    func refused(sound: String) {
        #expect(Self.stretch(Self.windows(12) { _ in [sound: 0.7] }, length: 12) == nil)
        #expect(Self.stretch(Self.windows(12) { _ in nil }, length: 12) == nil)
        // A hole in the listening is not bridged.
        let holes = Self.windows(12).filter { $0.start < 1 || $0.start > 10 }
        #expect(Self.stretch(holes, length: 12).map { $0.seconds < 3 } ?? true)
    }

    @Test("Silent, clipped and very quiet recordings are not used; a loud one is turned down and never too loud")
    func levels() throws {
        #expect(Self.stretch(Self.windows(10, loudness: -70, peak: -60), length: 10) == nil, "Live Photo or video without sound")
        #expect(Self.stretch(Self.windows(10, loudness: -20, peak: 0), length: 10) == nil)
        let loud = try #require(Self.stretch(Self.windows(10, loudness: -12, peak: -3), length: 10))
        #expect(loud.gain < -18 && -3 + loud.gain <= FilmOwnSound.ceiling)
        let quiet = try #require(Self.stretch(Self.windows(10, loudness: -52, peak: -40), length: 10))
        #expect(quiet.gain == FilmOwnSound.mostGain)
        // One knock in a quiet recording keeps it from being raised over it.
        #expect(Self.stretch(Self.windows(10, loudness: -52, peak: -8), length: 10) == nil)
    }

    @Test("A Live Photo's three seconds are enough, less than two are not")
    func short() {
        #expect(Self.stretch(Self.windows(3), length: 3)?.seconds == 3 && Self.stretch(Self.windows(1.5), length: 1.5) == nil)
    }

    @Test("Any recording: what is played was listened to, holds no refused window and stays inside it")
    func always() {
        var dice = SplitMix64(seed: 7)
        for _ in 0..<400 {
            let length = Double.random(in: 1...40, using: &dice), names = ["speech", "music", "wind", "wind_noise_microphone", "laughter"]
            let windows = Self.windows(length, loudness: .random(in: -65 ... -10, using: &dice), peak: .random(in: -30...0, using: &dice)) { _ in
                [names.randomElement(using: &dice) ?? "": Double.random(in: 0...0.5, using: &dice)]
            }
            guard let stretch = Self.stretch(windows, length: length, wanted: .random(in: 3...14, using: &dice)) else { continue }
            #expect(stretch.start >= 0 && stretch.seconds >= FilmOwnSound.shortest)
            #expect(stretch.start + stretch.seconds <= length + 1e-9)
            let end = stretch.start + stretch.seconds - 1e-9
            let inside = windows.filter { (one: Window) -> Bool in one.start < end && one.start + one.seconds > stretch.start + 1e-9 }
            #expect(inside.allSatisfy { FilmOwnSound.refusal(of: $0) == nil })
        }
    }

    @Test("The photo the film shows is listened to first, then what is near; far, slow-motion and too short ones never")
    func order() {
        let place = FilmSoundPlaceTests.hills, now = FilmSoundPlaceTests.date(7, 11)
        func one(_ id: String, north: Double = 0, seconds: Double = 12, live: Bool = false, slow: Bool = false, hours: Double = 0) -> FilmOwnSound.Candidate {
            .init(id: AssetID(id), coordinate: GeoCoordinate(latitude: place.latitude + north / 111_000, longitude: place.longitude),
                  taken: now.addingTimeInterval(hours * 3_600), seconds: seconds, isLivePhoto: live, isRetimed: slow)
        }
        let all = [one("far", north: 900), one("near", north: 60), one("slow", slow: true), one("shown", north: 200, live: true), one("snap", seconds: 1.2),
                   one("nextDay", hours: 26), one("live", north: 60, seconds: 3, live: true)]
        let asked = FilmOwnSound.order(all, at: place, taken: now, shown: ["shown"])
        #expect(asked == ["shown", "near", "live", "nextDay"] && asked.count <= FilmOwnSound.mostAsked)
        #expect(FilmOwnSound.order([], at: place, taken: nil, shown: []).isEmpty)
    }

    @Test("In Low Power Mode, when it is hot or full, the iPhone does not listen")
    func rests() {
        #expect(FilmOwnSound.mayListen(lowPower: false, isHot: false, freeBytes: nil))
        #expect(FilmOwnSound.mayListen(lowPower: false, isHot: false, freeBytes: 5_000_000_000))
        #expect(!FilmOwnSound.mayListen(lowPower: true, isHot: false, freeBytes: nil) && !FilmOwnSound.mayListen(lowPower: false, isHot: true, freeBytes: nil))
        #expect(!FilmOwnSound.mayListen(lowPower: false, isHot: false, freeBytes: 100_000_000))
    }

    @Test("The levels of a recording's windows are measured from its samples; one that reaches past its end counts only what is there")
    func measured() throws {
        let pace = 16_000.0
        // One second at half of full scale, one second silent, half a second at a tenth.
        let samples = (0..<40_000).map { index -> Float in index < 16_000 ? (index.isMultiple(of: 2) ? 0.5 : -0.5) : index < 32_000 ? 0 : 0.1 }
        let heard = [0.0, 1, 2, 3].map { FilmOwnSound.Heard(start: $0, seconds: 1, labels: ["wind": 0.3]) }
        let windows = FilmOwnSound.windows(of: samples, pace: pace, heard: heard)
        #expect(windows.count == 3, "nothing is there after 2.5 s")
        #expect(abs(windows[0].loudness + 6.02) < 0.01 && abs(windows[0].peak + 6.02) < 0.01 && windows[1].loudness < -150)
        #expect(windows[2].seconds == 0.5 && abs(windows[2].loudness + 20) < 0.01)
        #expect(windows.map(FilmOwnSound.refusal(of:)) == [nil, .silent, nil])
    }
}
