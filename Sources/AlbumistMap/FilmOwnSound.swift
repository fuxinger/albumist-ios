import Foundation
import AlbumistCore

/// The sound of the user's own video or Live Photo from a stop (Fuchs 23.12.2026: „Am besten Geräusche die direkt an dem Punkt“): which stretch
/// of it the film may play. Listening happens on the iPhone only (Apple's Sound Analysis), nothing is loaded from iCloud and nothing is stored.
///
/// The rule is strict, because people are in most videos: a stretch is taken only if every window of it was listened to and none has a voice,
/// music, wind on the microphone or a clipped level. Whatever could not be checked is not played.
public enum FilmOwnSound {
    /// What was heard in one window of a recording.
    public struct Window: Hashable, Sendable {
        /// Seconds from the recording's beginning.
        public var start: Double
        public var seconds: Double
        /// Mean and peak level, dB of full scale.
        public var loudness: Double
        public var peak: Double
        /// How sure the analysis is of each sound it knows (0 ... 1); nil: this window was not analysed.
        public var heard: [String: Double]?

        public init(start: Double, seconds: Double, loudness: Double, peak: Double, heard: [String: Double]?) {
            self.start = start
            self.seconds = seconds
            self.loudness = loudness
            self.peak = peak
            self.heard = heard
        }
    }

    /// A stretch of a recording and the gain it is played with.
    public struct Stretch: Hashable, Sendable {
        public var start: Double
        public var seconds: Double
        /// dB.
        public var gain: Double
    }

    /// Why a window is not played; the report counts them.
    public enum Refusal: String, Codable, CaseIterable, Hashable, Sendable { case unheard, voice, music, wind, clipped, silent, handling }

    /// Everything a person's mouth does, and what stands for people talking close by. A distant crowd (`crowd`) is a place's sound.
    public static let voices: Set<String> = [
        "speech", "shout", "yell", "battle_cry", "children_shouting", "screaming", "whispering", "laughter", "baby_laughter", "giggling", "snicker",
        "belly_laugh", "chuckle_chortle", "crying_sobbing", "baby_crying", "singing", "choir_singing", "yodeling", "rapping", "humming",
        "whistling", "breathing", "snoring", "gasp", "sigh", "cough", "sneeze", "burp", "hiccup", "babble", "chatter"
    ]
    public static let music: Set<String> = ["music"]
    public static let microphoneWind: Set<String> = ["wind_noise_microphone"]
    /// Not a person, but nothing a place should be remembered by.
    public static let disturbing: Set<String> = ["telephone", "ringtone", "siren", "civil_defense_siren", "alarm_clock", "car_horn", "toilet_flush"]

    /// From this certainty on a sound counts as heard. A voice must be all but ruled out.
    static let voiceFrom = 0.12, musicFrom = 0.25, windFrom = 0.35, disturbingFrom = 0.3
    /// Below this nothing but the microphone's own noise is left.
    static let silence = -58.0
    static let clips = -0.5
    /// A quiet recording is raised at most this much; what is still far below the wanted level then is not used.
    static let mostGain = 18.0
    static let tooQuiet = 10.0
    /// No peak above this at the wanted level (the draft's ceiling for places).
    static let ceiling = -10.0
    /// The shortest stretch worth playing. A Live Photo is about 3 s long in all.
    public static let shortest = 2.0

    public static func refusal(of window: Window) -> Refusal? {
        guard let heard = window.heard else { return .unheard }
        func most(_ names: Set<String>) -> Double { names.reduce(0) { max($0, heard[$1, default: 0]) } }
        if window.loudness < silence { return .silent }
        if window.peak > clips { return .clipped }
        if most(voices) >= voiceFrom { return .voice }
        if most(music) >= musicFrom { return .music }
        if most(microphoneWind) >= windFrom { return .wind }
        if most(disturbing) >= disturbingFrom { return .handling }
        return nil
    }

    /// What was heard in a window of a recording, before its level is measured.
    public struct Heard: Hashable, Sendable {
        public var start: Double
        public var seconds: Double
        public var labels: [String: Double]

        public init(start: Double, seconds: Double, labels: [String: Double]) {
            (self.start, self.seconds, self.labels) = (start, seconds, labels)
        }
    }

    /// The windows of a recording (`samples`, `pace` of them a second) that were listened to, with their levels. One that reaches past what
    /// was read ends there; the analysis fills its last window up with silence.
    public static func windows(of samples: [Float], pace: Double, heard: [Heard]) -> [Window] {
        heard.compactMap { one in
            let from = max(Int(one.start * pace), 0), to = min(Int((one.start + one.seconds) * pace), samples.count)
            guard to > from else { return nil }
            var power = 0.0, peak: Float = 0
            for sample in samples[from..<to] {
                power += Double(sample) * Double(sample)
                peak = max(peak, abs(sample))
            }
            func level(_ value: Double) -> Double { 20 * log10(max(value, 1e-9)) }
            return Window(start: Double(from) / pace, seconds: Double(to - from) / pace, loudness: level((power / Double(to - from)).squareRoot()),
                          peak: level(Double(peak)), heard: one.labels)
        }
    }

    /// The best stretch of a recording of `length` seconds for a scene of `wanted` seconds at `level` dB; nil: none may be played.
    ///
    /// Beside a refused window its neighbours fall away too (a word begins before the analysis is sure of it), and between two windows there may
    /// be no gap that nobody listened to.
    public static func stretch(in windows: [Window], length: Double, wanted: Double, level: Double) -> Stretch? {
        let windows = windows.sorted { $0.start < $1.start }
        let refused = windows.map { refusal(of: $0) != nil }
        let allowed = windows.indices.map { index in
            !refused[index] && !(index > 0 && refused[index - 1]) && !(index + 1 < windows.count && refused[index + 1])
        }
        var best: (stretch: Stretch, score: Double)?
        for first in windows.indices where allowed[first] {
            var last = first
            while last + 1 < windows.count, allowed[last + 1], windows[last + 1].start <= windows[last].start + windows[last].seconds + 0.01,
                  windows[last].start + windows[last].seconds - windows[first].start < wanted { last += 1 }
            let start = max(windows[first].start, 0), end = min(windows[last].start + windows[last].seconds, length, start + wanted)
            guard end - start >= shortest else { continue }
            let part = windows[first...last]
            let loud = loudness(of: part), peak = part.map(\.peak).max() ?? 0
            let gain = min(level - loud, mostGain, ceiling - peak)
            guard loud + gain >= level - tooQuiet else { continue }
            // Long, even, and without single loud knocks: a place's sound, not an event.
            let spread = (part.map(\.loudness).max() ?? loud) - (part.map(\.loudness).min() ?? loud)
            let score = min((end - start) / wanted, 1) - spread / 40 - max(level - loud - gain, 0) / 20
            if best.map({ score > $0.score + 1e-9 }) ?? true { best = (Stretch(start: start, seconds: end - start, gain: gain), score) }
        }
        return best?.stretch
    }

    private static func loudness(of windows: ArraySlice<Window>) -> Double {
        let power = windows.reduce(0) { $0 + pow(10, $1.loudness / 10) } / Double(max(windows.count, 1))
        return 10 * log10(max(power, 1e-12))
    }
}

// MARK: Which recordings are listened to

extension FilmOwnSound {
    /// A video or Live Photo of the trip that could carry a stop's sound.
    public struct Candidate: Hashable, Sendable {
        public var id: AssetID
        public var coordinate: GeoCoordinate?
        public var taken: Date?
        public var seconds: Double
        public var isLivePhoto: Bool
        /// Slow motion and time-lapse have no sound of the place, or a stretched one.
        public var isRetimed: Bool

        public init(id: AssetID, coordinate: GeoCoordinate?, taken: Date?, seconds: Double, isLivePhoto: Bool, isRetimed: Bool = false) {
            self.id = id
            self.coordinate = coordinate
            self.taken = taken
            self.seconds = seconds
            self.isLivePhoto = isLivePhoto
            self.isRetimed = isRetimed
        }
    }

    /// How many recordings are listened to for one stop, and how much of each: the film may not wait for it.
    public static let mostAsked = 4
    public static let mostListened = 20.0
    /// „Direkt an dem Punkt“: taken this close to the stop (metres).
    static let near = 400.0

    /// `candidates` of one stop in the order they are listened to: the photo the film shows there first (its picture and its sound belong
    /// together), then the nearest place and the nearest hour, a video before a Live Photo.
    public static func order(_ candidates: [Candidate], at place: GeoCoordinate, taken: Date?, shown: [AssetID],
                             most: Int = mostAsked) -> [AssetID] {
        func cost(_ one: Candidate) -> Double {
            let rank = shown.firstIndex(of: one.id).map { Double($0) } ?? 20
            let away = one.coordinate.map { GeoMath.distance($0, place) / 100 } ?? 100
            let hours = one.taken.flatMap { own in taken.map { abs(own.timeIntervalSince($0)) / 3_600 } } ?? 12
            return rank * 0.5 + away + min(hours, 24) * 0.25 + (one.isLivePhoto ? 1.5 : 0) + (one.seconds < 5 ? 0.5 : 0)
        }
        let fit = candidates.filter { one in
            let isHere = one.coordinate.map { GeoMath.distance($0, place) <= near } ?? shown.contains(one.id)
            return !one.isRetimed && one.seconds >= shortest && isHere
        }
        return fit.map { (cost: cost($0), id: $0.id) }.sorted { ($0.cost, $0.id.rawValue) < ($1.cost, $1.id.rawValue) }.prefix(most).map(\.id)
    }

    /// Whether the iPhone has the strength to listen now; if not, the stops take their place's typical sound.
    public static func mayListen(lowPower: Bool, isHot: Bool, freeBytes: Int64?) -> Bool {
        !lowPower && !isHot && (freeBytes ?? .max) > 200_000_000
    }
}
