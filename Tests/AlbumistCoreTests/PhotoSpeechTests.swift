import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Design review A144, D-67 (accessibility lens): VoiceOver named every photo of a grid only by its
/// date and time, so the photos of a day differed in nothing but their minutes. Now each photo says
/// where it was taken after its date (the cell's value, `PhotoSpeech`), when Albumist knows it from
/// the photo's location or the user's choice, as the photo view's title does (`PhotoTitle`); a place
/// guessed from the picture says nothing. Everything comes from what Albumist keeps on the iPhone.
@Suite("Photos in grids say where they were taken")
struct PhotoSpeechTests {
    static let berlin = TimeZone(identifier: "Europe/Berlin")!
    static let lisbon = PlaceComponents(isoCountryCode: "PT", country: "Portugal", locality: "Lissabon")
    static let now = Fixture.date("2026-11-21 12:00")

    static func facts(_ id: String, _ date: String?, place: PlaceComponents? = lisbon,
                      source: PlaceSource? = .gpsReverseGeocoded) -> AssetFacts {
        AssetFacts(asset: AssetSnapshot(id: AssetID(id), creationDate: date.map(Fixture.date)), place: place,
                   placeSource: source, timeZone: berlin)
    }

    /// Only a place from the photo's location or chosen by the user, the same as the photo view's
    /// title: one guessed from the picture, one not found yet and a photo without facts say none.
    @Test func onlyAPlaceWhereThePhotoWasTaken() {
        #expect(PhotoSpeech.place(of: Self.facts("a", "2024-10-12 14:32")) == "Lissabon")
        #expect(PhotoSpeech.place(of: Self.facts("a", "2024-10-12 14:32", source: .userAssigned)) == "Lissabon")
        #expect(PhotoSpeech.place(of: Self.facts("a", "2024-10-12 14:32", source: .contentInferred)) == nil)
        #expect(PhotoSpeech.place(of: Self.facts("a", "2024-10-12 14:32", source: .gpsUnresolved)) == nil)
        #expect(PhotoSpeech.place(of: Self.facts("a", "2024-10-12 14:32", place: nil, source: nil)) == nil)
        #expect(PhotoSpeech.place(of: nil) == nil)
        // On the water the sea, as the title names it; never a blank name.
        let sea = PlaceComponents(isoCountryCode: "PT", country: "Portugal", ocean: "Atlantischer Ozean")
        #expect(PhotoSpeech.place(of: Self.facts("a", "2024-10-12 14:32", place: sea)) == "Atlantischer Ozean")
        let blank = PlaceComponents(isoCountryCode: "PT", country: "Portugal", locality: "  ")
        #expect(PhotoSpeech.place(of: Self.facts("a", "2024-10-12 14:32", place: blank)) == "Portugal")
        let located = Self.facts("a", "2024-10-12 14:32")
        #expect(PhotoSpeech.place(of: located) == PhotoTitle(facts: located, now: Self.now, currentZone: Self.berlin).title)
    }

    /// A name is given as it is only when it begins and ends with a letter or a digit; every other
    /// name is trimmed as before (the place is named for every photo of "Unsortiert", so plain names
    /// skip the copy trimming makes), and a name of blanks gives way to the next one.
    @Test func namesAreTrimmedAsBefore() {
        func town(_ name: String) -> String? {
            PhotoTitle.placeName(PlaceComponents(isoCountryCode: "PT", country: "Portugal", locality: name))
        }
        #expect(town("Lissabon") == "Lissabon")
        #expect(town("São Paulo") == "São Paulo")
        #expect(town(" Lissabon\n") == "Lissabon")
        #expect(town("\u{00A0}Porto") == "Porto")
        #expect(town("Frankfurt (Oder)") == "Frankfurt (Oder)")
        #expect(town("Frankfurt (Oder) ") == "Frankfurt (Oder)")
        #expect(town("\u{00A0}\t") == "Portugal")
        #expect(town("") == "Portugal")
    }

    /// "Unsortiert" (`InboxDays`) and a suggestion's days (`PhotoGridSection.sections`) hand each
    /// photo its place, with a date and without one; a photo Albumist has no facts of has none.
    @Test func theGridsHandEachPhotoItsPlace() throws {
        let facts = FactsByID([Self.facts("a", "2024-10-12 14:32"),
                               Self.facts("b", "2024-10-12 15:00", source: .contentInferred),
                               Self.facts("c", nil)])
        let items = [LibraryBuckets.Item(id: "b", date: Fixture.date("2024-10-12 15:00")),
                     LibraryBuckets.Item(id: "a", date: Fixture.date("2024-10-12 14:32")),
                     LibraryBuckets.Item(id: "d", date: Fixture.date("2024-10-11 09:00")),
                     LibraryBuckets.Item(id: "c", date: nil)]
        let days = try #require(InboxDays.make(items, facts: facts, homeZone: Self.berlin, now: Self.now,
                                               currentZone: Self.berlin))
        let places = Dictionary(uniqueKeysWithValues: days.sections.flatMap(\.entries).map { ($0.id.rawValue, $0.place) })
        let expected: [String: String?] = ["a": "Lissabon", "b": nil, "c": "Lissabon", "d": nil]
        #expect(places == expected, "\(places)")

        let photoDays = PhotoDays.group(["a", "b"], facts: ["a": Self.facts("a", "2024-10-12 14:32"),
                                                          "b": Self.facts("b", "2024-10-12 15:00", source: .contentInferred)],
                                        fallback: Self.berlin)
        let sections = PhotoGridSection.sections(photoDays, wallClock: { _ in nil },
                                                 place: { PhotoSpeech.place(of: facts[$0]) })
        #expect(sections.flatMap(\.entries).map(\.place) == ["Lissabon", nil])
        // Without a place given, as before: none.
        #expect(PhotoGridSection.sections(photoDays) { _ in nil }.flatMap(\.entries).allSatisfy { $0.place == nil })
    }

    /// One value per cell: a video's length first, as VoiceOver heard it before the place came (the UI tests read its
    /// start), then the place; either alone; nothing without both, and an empty part says nothing (UI run 49773632670:
    /// a value of the cell's own hid the length).
    @Test func aVideoSaysItsLengthThenWhereItWasTaken() {
        #expect(PhotoSpeech.value(length: "Video, 4 Sekunden", place: "München") == "Video, 4 Sekunden, München")
        #expect(PhotoSpeech.value(length: "Video, 4 Sekunden", place: nil) == "Video, 4 Sekunden")
        #expect(PhotoSpeech.value(length: nil, place: "Lissabon") == "Lissabon")
        #expect(PhotoSpeech.value(length: nil, place: nil) == nil)
        #expect(PhotoSpeech.value(length: "", place: "") == nil)
        #expect(PhotoSpeech.value(length: "", place: "Lissabon") == "Lissabon")
    }
}
