import Foundation

/// What lies over a picture of a flight's ground (`FilmGroundShot`): two layers of the film's own, blended with it, so that the
/// pictures look like one piece. Apple's picture itself is never worked over.
public struct FilmGroundLook: Sendable, Equatable {
    /// Blended as colour burn: takes away the veil (`FilmGroundVeil`) and what is too light beside the other pictures
    /// (`FilmGroundTone`); nil where nothing is.
    public var burn: FilmGroundVeil.Layer?
    /// Then blended as colour dodge, one colour all over: what is too dark beside the others.
    public var dodge: SIMD3<Double>

    public init(burn: FilmGroundVeil.Layer? = nil, dodge: SIMD3<Double> = .zero) {
        self.burn = burn
        self.dodge = dodge
    }

    public static let none = FilmGroundLook()
    public var isNone: Bool { self == .none }

    /// How the pictures of `flight` look with their veils and without (`FilmGroundVeil.lifted`), the first one's first. `small`: the
    /// pictures in small as Apple took them; `veils`: the layers of those that have a veil.
    public static func looks(_ shots: [FilmGroundShot], flight: Range<Int>, small: [Int: FilmGroundTone.Small],
                             veils: [Int: FilmGroundVeil.Layer]) -> [(veiled: FilmGroundLook, clear: FilmGroundLook)] {
        let burns = flight.map { veils[$0]?.laid(FilmGroundVeil.strength(at: shots[$0].camera.distance)) }
        var clear = small
        for (index, burn) in zip(flight, burns) { clear[index] = small[index]?.burnt(burn) }
        // Each kind beside its own kind: what the veil made lighter is no other tone.
        let tones = FilmGroundTone.tones(shots, flight: flight, small: small), clearTones = FilmGroundTone.tones(shots, flight: flight, small: clear)
        return flight.enumerated().map { place, index in
            (look(small[index], burn: nil, tone: tones[place]), look(clear[index], burn: burns[place], tone: clearTones[place]))
        }
    }

    /// `burn` over a picture, and over that the tone `tone`; `small`: the picture under `burn`.
    private static func look(_ small: FilmGroundTone.Small?, burn: FilmGroundVeil.Layer?, tone: SIMD3<Double>) -> FilmGroundLook {
        guard let small, max(abs(tone.x), abs(tone.y), abs(tone.z)) > 0.02 else { return FilmGroundLook(burn: burn) }
        let wash = FilmGroundTone.wash(tone, over: small), layer = (burn ?? .none).burnt(wash.burn)
        return FilmGroundLook(burn: layer.isNone ? nil : layer, dodge: wash.dodge)
    }
}

/// How the pictures of a film look, each worked out once: those of a flight together, when the first of them is asked for, so that
/// they fit beside each other. One that comes only after that (the film sets off without it after a while) has its veil taken away
/// like the others, but gets no tone: they were worked out without it and have none either.
public struct FilmGroundLooks: Sendable {
    private var found: [Int: (veiled: FilmGroundLook, clear: FilmGroundLook)] = [:]
    /// The first shot of each flight that is worked out.
    private var flights: Set<Int> = []

    public init() {}

    /// How picture `index` of `shots` looks; `small`, `veils`: of the pictures there by now, as for `FilmGroundLook.looks`.
    public mutating func look(_ index: Int, of shots: [FilmGroundShot], small: [Int: FilmGroundTone.Small],
                              veils: [Int: FilmGroundVeil.Layer]) -> (veiled: FilmGroundLook, clear: FilmGroundLook) {
        if let look = found[index] { return look }
        guard let flight = FilmGroundTone.flights(shots).first(where: { $0.contains(index) }) else { return (.none, .none) }
        var look = (veiled: FilmGroundLook.none, clear: FilmGroundLook(burn: veils[index]?.laid(FilmGroundVeil.strength(at: shots[index].camera.distance))))
        if flights.insert(flight.lowerBound).inserted {
            let all = FilmGroundLook.looks(shots, flight: flight, small: small, veils: veils)
            for (shot, look) in zip(flight, all) where small[shot] != nil { found[shot] = look }
            look = found[index] ?? look
        }
        found[index] = look
        return look
    }
}
