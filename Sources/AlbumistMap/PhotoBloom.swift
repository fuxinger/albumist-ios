import Foundation

/// How a stop's photo comes out of its place on the map (Fable's idea 4, „Das Foto blüht in zwei Takten auf“; Fuchs
/// 3.12.2026: „Gleich Idee 4 bauen“, after Build 58: the photos should grow slower). Fable's test: „drei Fassungen als
/// Aufnahme nebeneinander (1,0 s; 1,6 s; zwei Takte); der Besitzer wählt“.
public enum PhotoBloom: Hashable, Sendable {
    /// One growth from its place to the whole screen in this many seconds (Build 58: `TripFlight.photoGrow`, 0.6 s).
    case grows(seconds: Double)
    /// Two beats (Fable: „0,0 s Lichtring am Ort. 0,2 bis 0,8 s hebt sich das Foto als kleine Karte ab. 0,8 bis 1,3 s
    /// steht es. 1,3 bis 2,6 s wächst es weich zum Vollbild“): the photo lifts from its place as a small card and stands
    /// just above it, the place and its ring of light under it („Man sieht erst, woher das Foto kommt“), then grows
    /// softly to the whole screen.
    case twoBeats
    /// Two beats, tighter (film review 4.12.2026, the combined film: „Aufblühen 0,15/0,6/1,0/1,9 s statt 0,2/0,8/1,3/2,6
    /// s“); Fuchs decides by the recording whether they still read as two beats, else the old times stay.
    case tightBeats

    /// Build 58's growth.
    public static let build58 = PhotoBloom.grows(seconds: TripFlight.photoGrow)

    /// Seconds after the landing: the photo starts to grow (or to lift), stands as a small card (two beats only), grows
    /// on to the whole screen, and fills it.
    struct Times: Hashable, Sendable {
        var open: Double
        var standing: Double
        var growing: Double
        var full: Double
    }

    var times: Times {
        switch self {
        case .grows(let seconds):
            let open = TripFlight.photoDelay
            return Times(open: open, standing: open, growing: open, full: open + max(seconds, 0.1))
        case .twoBeats:
            return Times(open: Self.liftStart, standing: Self.standStart, growing: Self.growStart, full: Self.fullAt)
        case .tightBeats:
            return Times(open: Self.tightLift, standing: Self.tightStand, growing: Self.tightGrow, full: Self.tightFull)
        }
    }

    /// How far the photo has grown when its last growth to the whole screen begins: the small card's size with two
    /// beats, its round marker's with one.
    var growthBeforeLastBeat: Double { self == .twoBeats || self == .tightBeats ? Self.cardGrowth : 0 }

    static let liftStart = 0.2
    static let standStart = 0.8
    static let growStart = 1.3
    static let fullAt = 2.6
    static let tightLift = 0.15
    static let tightStand = 0.6
    static let tightGrow = 1.0
    static let tightFull = 1.9
    /// The small card: this share of the way from its round marker to the whole screen, about a quarter of the
    /// screen's width (Fable, T1a: „als kleine Karte (etwa ein Viertel der Bildbreite)“; on 390 × 844 points about
    /// 98 × 180 points).
    static let cardGrowth = 0.18
}
