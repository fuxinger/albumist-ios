import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// What the sound learns of a trip, whose recordings the app carries, and what the report says.
@Suite("Trip film: what the sound knows and where it comes from")
struct FilmSoundTripTests {
    /// Photos of the sea at one place and of a town at the next, one of ten a Live Photo.
    static func trip() -> (sound: FilmSoundTrip, stops: Int) {
        let places = [GeoCoordinate(latitude: 43.5, longitude: 10.3), GeoCoordinate(latitude: 43.32, longitude: 11.33)]
        let geometry = PlaybackFixture.geometry([(places[0], 0), (places[1], 1)])
        let facts = places.indices.flatMap { place in
            (0..<20).map { index -> AssetFacts in
                let taken = Date(timeIntervalSince1970: 1_757_500_000 + Double(place) * 86_400 + Double(index) * 600)
                let asset = AssetSnapshot(id: AssetID("p\(place)-\(index)"), kind: .image, subtypes: index % 10 == 3 ? [.livePhoto] : [],
                                          creationDate: taken, location: places[place], pixelWidth: 4032, pixelHeight: 3024)
                return AssetFacts(asset: asset, tripID: geometry.id, keywords: place == 0 ? ["beach", "ocean"] : ["street", "church_exterior"],
                                  contentKnown: true)
            }
        }
        var photos = TripPhotos.collect(geometry: geometry, facts: facts, looks: true)
        photos.locations = Dictionary(uniqueKeysWithValues: facts.compactMap { fact in fact.asset.location.map { (fact.asset.id, $0) } })
        let journey = FilmJourney(geometry: geometry, photos: photos, choices: 3)
        let stops = TripFlight.stops(of: journey.stations, geometry: geometry)
        return (FilmSoundTrip(journey: journey, stops: stops, photos: photos), stops.count)
    }

    @Test("Each stop has what its photos show, when they were taken, and the videos and Live Photos from there")
    func stops() throws {
        let (sound, stops) = Self.trip()
        #expect(sound.stops.count == stops && stops == 2)
        #expect(sound.stops[0].scene.shows(.sea) && !sound.stops[0].scene.shows(.city))
        #expect(sound.stops[1].scene.shows(.city) && sound.stops[1].scene.shows(.church) && sound.stops[1].scene.taken != nil)
        #expect(Set(sound.stops[0].recordings.map(\.id)) == [AssetID("p0-3"), AssetID("p0-13")])
        #expect(sound.stops.allSatisfy { !$0.shown.isEmpty })
    }

    /// Z822: the photos the film shows counted twice, so one beach photo among them was two, enough for the sea.
    @Test("One beach photo of a town is no coast, however many it has and whether the film shows it; two are", arguments: [6, 8, 10, 13], [1, 2])
    func oneBeachPhoto(count: Int, beaches: Int) {
        let towns = [GeoCoordinate(latitude: 48, longitude: 11), GeoCoordinate(latitude: 48.4, longitude: 11.6)]
        let geometry = PlaybackFixture.geometry([(towns[0], 0), (towns[1], 1)])
        let facts = towns.indices.flatMap { place in
            (0..<count).map { index -> AssetFacts in
                let taken = Date(timeIntervalSince1970: 1_781_600_000 + Double(place) * 86_400 + Double(index) * 600)
                let asset = AssetSnapshot(id: AssetID("p\(place)-\(index)"), creationDate: taken, location: towns[place], pixelWidth: 4032, pixelHeight: 3024,
                                          isFavorite: index < beaches)
                return AssetFacts(asset: asset, tripID: geometry.id, keywords: index < beaches && place == 0 ? ["beach"] : ["street"], contentKnown: true)
            }
        }
        let photos = TripPhotos.collect(geometry: geometry, facts: facts, looks: true), journey = FilmJourney(geometry: geometry, photos: photos, choices: 3)
        let sound = FilmSoundTrip(journey: journey, stops: TripFlight.stops(of: journey.stations, geometry: geometry), photos: photos)
        let scene = sound.stops[0].scene
        #expect(sound.stops[0].shown.contains(AssetID("p0-0")), "the film shows it")
        #expect(scene.shows(.sea) == (beaches == 2) && scene.shows(.city), "\(scene.motifs)")
    }

    @Test("The album's pages: the place of the first photo that has one; a trip without places has no sound of its own")
    func pages() throws {
        func trip(_ name: String, _ day: Double, at place: GeoCoordinate?) -> TravelBookTrip {
            let photos = (0..<5).map { AssetID("\(name)-\($0)") }, start = Date(timeIntervalSince1970: 1_700_000_000 + day * 86_400)
            let looks = photos.map { ($0, PhotoPair.Look(taken: start, keywords: ["beach"], aspect: 1.33, beauty: 0.5)) }
            return TravelBookTrip(id: AlbumistID(name), title: name, start: start, end: start, photos: photos,
                                  looks: Dictionary(uniqueKeysWithValues: looks), places: place.map { [photos[1]: $0] } ?? [:])
        }
        let sea = GeoCoordinate(latitude: 40, longitude: 10)
        let own = trip("own", 90, at: nil), others = (0..<3).map { trip("other\($0)", Double($0), at: $0 == 1 ? nil : sea) }
        let pages = TravelBookPages(trip: own, others: others, version: .long, calendar: Calendar(identifier: .gregorian))
        let scenes = FilmSoundTrip.scenes(of: pages, trips: others + [own])
        #expect(scenes.count == pages.right.count * 2)
        for (index, scene) in scenes.enumerated() {
            let page = index.isMultiple(of: 2) ? pages.right[index / 2] : pages.left.indices.contains(index / 2) ? pages.left[index / 2] : nil
            let isKnown = page.map { page in
                page.trip != own.id && page.trip != others[1].id && page.prints.contains { $0.photo.rawValue.hasSuffix("-1") }
            } ?? false
            #expect((scene != nil) == isKnown, "page \(index)")
            #expect(scene.map { $0.shows(.sea) } ?? true)
        }
    }

    // MARK: The files

    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("App/Albumist/Map/Resources/FilmSound")

    @Test("The app carries every sound and the music, nothing else, and all of it is small")
    func files() throws {
        let found = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path).filter { !$0.hasPrefix(".") && !$0.hasSuffix(".txt") }
        let wanted = (FilmSound.allCases.map(\.file) + [FilmTune.file]).map { "\($0).\(FilmSound.fileKind)" }
        #expect(Set(found) == Set(wanted))
        let sizes = try found.map { try Data(contentsOf: Self.folder.appendingPathComponent($0)).count }
        #expect(sizes.allSatisfy { $0 > 1_500 } && sizes.reduce(0, +) < 7_000_000, "\(sizes.reduce(0, +)) bytes")
    }

    @Test("Every recording has its page, its author and its licence; those that ask for a name are named, and the music in its author's words")
    func credits() {
        for sound in FilmSound.allCases {
            let one = sound.recording
            #expect(one.number > 10_000 && !one.author.isEmpty && !one.title.isEmpty && one.address.hasSuffix("/\(one.number)/"))
        }
        #expect(FilmSoundCredits.named.map(\.author) == ["jantov", "evernaut", "GiovanniProvenzale"])
        #expect(FilmSoundCredits.named.map(\.licence) == [.attribution3, .attribution4, .attribution4])
        #expect(FilmSoundCredits.named.count + FilmSoundCredits.free.count == Set(FilmSound.allCases.map(\.recording.number)).count)
        for one in FilmSoundCredits.named {
            let line = FilmSoundCredits.line(one)
            #expect(line.contains(one.author) && line.contains(one.licence.rawValue) && line.contains(one.address) && line.contains("shortened"))
        }
        #expect(FilmSoundCredits.licences == "CC BY 3.0: https://creativecommons.org/licenses/by/3.0/\nCC BY 4.0: https://creativecommons.org/licenses/by/4.0/")
        #expect(FilmSoundCredits.music.contains("\u{201C}History Repeats (Instrumental)\u{201D} by Josh Woodward, CC BY 4.0"))
        #expect(FilmSoundCredits.music.hasSuffix("Free download: https://www.joshwoodward.com/"))
    }

    @Test("Together the players only turn down, and the levels are the draft's")
    func mix() {
        // What a cue at `level` has at the end: its file, its share, what the limiter adds and what the output takes away.
        func heard(_ level: Double) -> Double { FilmSound.level + (level - FilmSoundCue.loudest) + FilmSoundMix.gain + FilmSoundMix.peak }
        #expect(abs(heard(-20) - (-20 + 7.46)) < 1e-9)
        let music = -15 + (-10 - FilmSoundMix.loudestMusic) + 20 * log10(FilmSoundMix.music) + FilmSoundMix.gain + FilmSoundMix.peak
        #expect(abs(music - (-15 - 10 + 5.46)) < 1e-9 && FilmSoundMix.music < 1 && FilmSoundMix.gain < 40)
        for pan in [-1.0, -0.3, 0, 1] {
            let sides = FilmSoundCue(source: .clip(.hand), group: .book, start: 0, level: -20, pan: pan).sides
            #expect(abs(sides.left * sides.left + sides.right * sides.right - 1.44) < 1e-9 && (pan <= 0) == (sides.left >= sides.right - 1e-9))
        }
    }

    // MARK: The report

    @Test("The album's and the sound's lines are still there after the app was closed")
    func stored() throws {
        var film = FilmMeasurement(stops: 6, calm: false, length: 90)
        film.book = TravelBookMeasurement(problem: "warm")
        var sound = FilmSoundMeasurement()
        (sound.ready, sound.sounds, sound.cuts, sound.stops, sound.withRecordings) = (0.31, 84, 6, 6, 3)
        (sound.listened, sound.own, sound.late, sound.listening, sound.refused) = (7, 2, 1, 3.44, ["voice": 12, "wind": 3])
        film.sound = sound
        let back = try JSONDecoder().decode(FilmMeasurement.self, from: JSONEncoder().encode(film))
        #expect(back.book == film.book && back.sound == sound && back.lines == film.lines)
        #expect(film.lines.last == "map film sound: on, ready after 0.3 s, sounds 84, left out 0, music cuts 6, gaps 0, beside own music no, interruptions 0; "
            + "own recordings at 3 of 6 stops, listened to 7 in 3.4 s, played at 2, too late 1, refused voice 12, wind 3")
        sound = FilmSoundMeasurement()
        (sound.isOn, sound.deaf) = (false, "low power")
        #expect(sound.line.hasPrefix("map film sound: off, ") && sound.line.hasSuffix("not listened (low power)"))
        sound.problem = "no output"
        #expect(sound.line.hasPrefix("map film sound: none (no output); "))
    }
}
