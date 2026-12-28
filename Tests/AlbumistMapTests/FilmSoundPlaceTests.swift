import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Which sound a place has when the user's own recordings have none (Fuchs 23.12.2026: „ansonsten Orts übliche“). A wrong sound is worse than
/// none, so most of these tests are about what must not be heard.
@Suite("Trip film: a place's typical sound")
struct FilmSoundPlaceTests {
    static func date(_ month: Int, _ hour: Double, day: Int = 15) -> Date {
        var parts = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(secondsFromGMT: 0), year: 2026, month: month, day: day)
        parts.second = Int(hour * 3_600)
        return parts.date ?? .distantPast
    }

    static func look(_ keywords: String...) -> PhotoPair.Look { PhotoPair.Look(taken: nil, keywords: Set(keywords), aspect: 1.5) }

    static let hills = GeoCoordinate(latitude: 43.1, longitude: 11.8), coast = GeoCoordinate(latitude: 43.5, longitude: 10.3)
    static let hamburg = GeoCoordinate(latitude: 53.5, longitude: 10), tokyo = GeoCoordinate(latitude: 35.7, longitude: 139.7)
    static let reykjavik = GeoCoordinate(latitude: 64.1, longitude: -21.9), sydney = GeoCoordinate(latitude: -33.9, longitude: 151.2)

    static func sounds(_ place: GeoCoordinate, _ motifs: [FilmMotif], month: Int = 7, hour: Double = 11, altitude: Double? = nil) -> Set<FilmSound> {
        // Noon by the sun at the place's own longitude.
        let taken = date(month, hour).addingTimeInterval(-place.longitude / 15 * 3_600)
        let shown = Dictionary(uniqueKeysWithValues: motifs.map { ($0, 0.5) })
        let sound = FilmAtmosphere(FilmSoundScene(coordinate: place, altitude: altitude, taken: taken, motifs: shown))
        return Set(sound.beds.map(\.sound) + [sound.accent?.sound].compactMap { $0 })
    }

    @Test("Cicadas only on a warm day in the south, crickets only on a warm evening")
    func insects() {
        #expect(Self.sounds(Self.hills, [.green]) == [.cicadas])
        #expect(Self.sounds(Self.hamburg, [.green]) == [.songbirds])
        #expect(!Self.sounds(Self.hills, [.green], month: 3).contains(.cicadas))
        #expect(!Self.sounds(Self.hills, [.green], hour: 22).contains(.cicadas))
        #expect(!Self.sounds(Self.hills, [.green], altitude: 1_500).contains(.cicadas))
        #expect(!Self.sounds(Self.tokyo, [.green]).contains(.cicadas), "cicadas of Italy in Japan")
        #expect(Self.sounds(Self.hills, [.green], hour: 22) == [.crickets])
        #expect(Self.sounds(Self.hills, [.green], month: 1, hour: 22) == [.wind])
        #expect(Self.sounds(Self.reykjavik, [.green], hour: 23.9) == [.wind])
        // January is the height of summer there.
        #expect(Self.sounds(Self.sydney, [.green], month: 1, hour: 22) == [.crickets] && Self.sounds(Self.sydney, [.green], month: 7, hour: 22) == [.wind])
    }

    @Test("Gulls only by day at the sea, never at a lake or in the tropics")
    func sea() {
        #expect(Self.sounds(Self.hamburg, [.sea]) == [.waves, .gulls])
        #expect(Self.sounds(Self.hamburg, [.sea], hour: 23) == [.waves])
        #expect(Self.sounds(GeoCoordinate(latitude: 7.9, longitude: 98.3), [.sea]) == [.waves])
        #expect(!Self.sounds(Self.hills, []).contains(.gulls))
        #expect(FilmMotif.shares(of: [Self.look("lake", "water")]).isEmpty)
    }

    @Test("A town has people by day and a quiet street in the evening, and at an unknown hour neither")
    func town() {
        #expect(Self.sounds(Self.tokyo, [.city]) == [.square] && Self.sounds(Self.tokyo, [.city], hour: 21) == [.evening])
        let unknown = FilmAtmosphere(FilmSoundScene(coordinate: Self.tokyo, motifs: [.city: 1, .green: 1, .church: 1]))
        #expect(unknown == .neutral)
        // Swifts are gone in September, and there are none outside Europe.
        #expect(Self.sounds(Self.hills, [.city], month: 6).contains(.summerHills) && !Self.sounds(Self.hills, [.city], month: 9).contains(.summerHills))
        #expect(!Self.sounds(Self.tokyo, [.city], month: 6).contains(.summerHills))
    }

    @Test("Bells ring only where a church is seen, by day, in a country with church bells, and at no two stops in a row")
    func bells() {
        #expect(Self.sounds(Self.hills, [.church, .green]).contains(.villageBell) && Self.sounds(Self.hills, [.church, .city]).contains(.cityBells))
        #expect(Self.sounds(Self.hills, [.green]).isDisjoint(with: [.villageBell, .cityBells]))
        #expect(!Self.sounds(Self.hills, [.church], hour: 23).contains(.villageBell) && !Self.sounds(Self.hills, [.church], hour: 5).contains(.villageBell))
        for place in [Self.tokyo, GeoCoordinate(latitude: 41.0, longitude: 28.98), GeoCoordinate(latitude: 31.6, longitude: -8)] {
            #expect(Self.sounds(place, [.church]).isDisjoint(with: [.villageBell, .cityBells]), "\(place)")
        }
        let church = FilmSoundScore.Stop(scene: FilmSoundScene(coordinate: Self.hills, taken: Self.date(7, 11), motifs: [.church: 1]), photos: 1)
        #expect(FilmSoundScore.atmospheres([church, church, church]).map { $0.accent != nil } == [true, false, true])
    }

    @Test("Mountains, snow, desert and heights have wind; a place nobody knows anything of has only soft air")
    func wind() {
        for motif in [FilmMotif.heights, .snow, .desert] { #expect(Self.sounds(Self.hills, [motif], month: 1) == [.wind]) }
        #expect(Self.sounds(Self.hills, [], altitude: 2_400) == [.wind])
        #expect(FilmAtmosphere(FilmSoundScene(coordinate: Self.hills)).isNeutral)
        #expect(Self.sounds(Self.hills, [.snow, .green]).isDisjoint(with: [.cicadas, .songbirds]))
        #expect(Self.sounds(Self.tokyo, [.forest]) == [.leaves] && Self.sounds(Self.reykjavik, [.waterfall]) == [.waterfall])
        #expect(Self.sounds(Self.hamburg, [.brook], month: 1) == [.brook] && !Self.sounds(Self.hamburg, [.brook, .city]).contains(.brook))
    }

    @Test("One photo among many does not make a sound, and a photo not looked at yet counts for none")
    func shares() {
        let sea = Self.look("ocean"), town = Self.look("street"), none: PhotoPair.Look? = nil
        #expect(FilmMotif.shares(of: [sea]) == [.sea: 1])
        #expect(FilmMotif.shares(of: [sea, town, town, town, town])[.sea] == nil)
        #expect(FilmMotif.shares(of: [sea, sea, town, town, town])[.sea] == 0.4)
        #expect(FilmMotif.shares(of: [none, none]).isEmpty && FilmMotif.shares(of: []).isEmpty)
        let few = FilmSoundScene(coordinate: Self.coast, taken: Self.date(7, 11), motifs: [.sea: 0.1])
        #expect(!FilmAtmosphere(few).beds.contains { $0.sound == .waves })
    }

    @Test("Every label a motif listens to is one the image analysis has")
    func labels() {
        func labels(_ criterion: SearchCriterion) -> [String] {
            switch criterion {
            case .label(let label): [label]
            case .category(let category): Array(ImageTaxonomy.byID[category]?.visionIdentifiers ?? [])
            case .any(let list), .all(let list): list.flatMap(labels)
            default: []
            }
        }
        let known = Set(SearchLexicon.shared.entries.flatMap { labels($0.criterion) })
        for motif in FilmMotif.allCases { #expect(motif.labels.isSubset(of: known), "\(motif): \(motif.labels.subtracting(known))") }
    }

    @Test("Any place at any hour of any month: at most two beds, never insects in snow, never a bell at night")
    func everywhere() {
        for latitude in stride(from: -80.0, through: 80, by: 16) {
            for longitude in stride(from: -180.0, to: 180, by: 36) {
                for month in 1...12 {
                    for hour in stride(from: 0.0, to: 24, by: 4) {
                        for motifs in [[], [.snow, .green], [.city, .church], [.sea, .forest, .heights]] as [[FilmMotif]] {
                            let place = GeoCoordinate(latitude: latitude, longitude: longitude)
                            let shown = Dictionary(uniqueKeysWithValues: motifs.map { ($0, 1.0) })
                            let scene = FilmSoundScene(coordinate: place, taken: Self.date(month, hour), motifs: shown)
                            let sound = FilmAtmosphere(scene), sun = scene.sun ?? 0
                            let isFine = (1...2).contains(sound.beds.count) && Set(sound.beds.map(\.sound)).count == sound.beds.count
                                && !(motifs.contains(.snow) && sound.beds.contains { [.cicadas, .crickets, .songbirds].contains($0.sound) })
                                && (sound.accent == nil || (8...21).contains(scene.hour ?? 0))
                                && !(sun < 0 && sound.beds.contains { [.gulls, .cicadas, .songbirds, .park, .summerHills].contains($0.sound) })
                            if !isFine { Issue.record("\(scene): \(sound)") }
                        }
                    }
                }
            }
        }
    }
}
