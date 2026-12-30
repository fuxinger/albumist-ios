#if ALBUMIST_OWNER
import Foundation

/// The nine fixed places of the rule for photos with water (A272): a photo has to fit its own place better than it fits these. The rule was
/// learned with exactly them and does not work without.
struct LandingReferences: Sendable {
    struct Place: Sendable {
        let latitude: Double
        let longitude: Double
        /// From the ground, and from as high as the phone said.
        let skylines: [LandingSkyline]
    }

    let places: [Place]

    static let nine = LandingReferences(text: text)

    /// Those more than 1.5 degrees from the photo's place.
    func far(from latitude: Double, _ longitude: Double) -> [Place] {
        places.filter { hypot($0.latitude - latitude, $0.longitude - longitude) > 1.5 }
    }

    /// Numbers of three bits a piece, two pieces a byte; the fourth bit says that the number goes on.
    private struct Reader {
        let bytes: [UInt8]
        var at = 0

        mutating func number() -> Int? {
            var value = 0, shift = 0
            while at < bytes.count * 2, shift < 60 {
                let piece = Int(at.isMultiple(of: 2) ? bytes[at / 2] & 15 : bytes[at / 2] >> 4)
                at += 1
                value |= (piece & 7) << shift
                shift += 3
                if piece & 8 == 0 { return value }
            }
            return nil
        }

        /// Ones and zeros as the lengths of their stretches.
        mutating func bits(_ count: Int) -> [Bool]? {
            guard var bit = number().map({ $0 == 1 }), let stretches = number(), stretches <= count else { return nil }
            var bits: [Bool] = []
            for _ in 0..<stretches {
                guard let length = number(), length <= count - bits.count else { return nil }
                bits += [Bool](repeating: bit, count: length)
                bit.toggle()
            }
            return bits.count == count ? bits : nil
        }

        mutating func skyline() -> LandingSkyline? {
            var up: [Float] = [], height = 0
            for _ in 0..<LandingSkyline.directions {
                guard let step = number() else { return nil }
                height += step.isMultiple(of: 2) ? step / 2 : -(step + 1) / 2
                up.append(Float(Double(height) * 0.002))
            }
            let steps = LandingSkyline.steps.count
            guard let near = bits(LandingSkyline.directions), let shore = bits(720 * steps) else { return nil }
            // Written step by step, needed direction by direction. Of the distance the rule only asks whether it is below 150 m.
            return LandingSkyline(up: up, far: near.map { $0 ? 100 : 10_000 }, shore: (0..<720).flatMap { direction in
                (0..<steps).map { shore[$0 * 720 + direction] ? 1 : 0 }
            })
        }
    }

    /// Nothing at all if one of them cannot be read: the rule needs its places.
    init(text: String) {
        var reader = Reader(bytes: [UInt8](Data(base64Encoded: text, options: .ignoreUnknownCharacters) ?? Data())), places: [Place] = []
        let count = reader.number() ?? 0
        for _ in 0..<count {
            guard let north = reader.number(), let east = reader.number(), let eyes = reader.number(), (1...2).contains(eyes) else { break }
            let skylines = (0..<eyes).compactMap { _ in reader.skyline() }
            guard skylines.count == eyes, skylines.allSatisfy(\.isRight) else { break }
            places.append(Place(latitude: Double(north) / 10 - 90, longitude: Double(east) / 10 - 180, skylines: skylines))
        }
        self.places = places.count == count ? places : []
    }
}
#endif
