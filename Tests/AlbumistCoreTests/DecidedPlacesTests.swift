import Foundation
import Testing
@testable import AlbumistCore

/// Z508: "Hessen" that is a town once its name is known is another suggestion of the same photos. What the user decided goes on.
@Suite("Z508: what the user decided about a place goes on under its new name")
struct DecidedPlacesTests {
    static func photos(_ range: Range<Int>) -> Set<AssetID> { Set(range.map { AssetID("p\($0)") }) }
    static func place(_ id: String, _ photos: Set<AssetID>, _ kind: ProposalKind = .placeCollection(.locality)) -> AlbumProposal {
        AlbumProposal(id: AlbumistID(id), kind: kind, title: id, assetIDs: photos)
    }

    static let everything = photos(0..<1_000)
    static let (region, town) = (AlbumistID("Hessen"), AlbumistID("Fulda"))
    static func ids(_ names: String...) -> Set<AlbumistID> { Set(names.map { AlbumistID($0) }) }
    static func said(_ found: [AlbumistID: AlbumistID]) -> [String: String] {
        found.reduce(into: [:]) { $0[$1.key.rawValue] = $1.value.rawValue }
    }

    /// `steps`: the suggestions as they were made, one set after the other; decided after the first. The last names what `id` is.
    static func next(of id: String, _ steps: [[AlbumProposal]], decided more: String...) -> [String: String] {
        var places = DecidedPlaces()
        let decided = Set((more + [id]).map { AlbumistID($0) })
        for (before, now) in zip(steps, steps.dropFirst()) {
            places.note(before, decided: decided, library: everything)
            let found = places.successors(among: now, decided: decided, first: [])
            if !found.isEmpty { return said(found) }
        }
        return [:]
    }

    @Test func theSamePhotosUnderAnotherName() {
        let region = Self.place("Hessen", Self.photos(0..<126)), other = Self.place("Rom", Self.photos(200..<300))
        #expect(Self.next(of: "Hessen", [[region, other], [other, Self.place("Fulda", Self.photos(0..<126))]]) == ["Hessen": "Fulda"])
        // A place the user is often at: 55 photos, then 58.
        let often = Self.place("Oft", Self.photos(0..<58), .frequentPlace)
        #expect(Self.next(of: "Fulda", [[Self.place("Fulda", Self.photos(0..<55))], [often]]) == ["Fulda": "Oft"])
    }

    /// Its towns come one after the other: it loses its photos to the town step by step, and the town is a suggestion before.
    @Test func stepByStep() {
        let steps = [(126, 0), (84, 42), (20, 106), (0, 126)].map { region, town in
            [Self.place("Hessen", Self.photos(0..<region)), Self.place("Fulda", Self.photos(region..<(region + town)))]
                .filter { !$0.assetIDs.isEmpty }
        }
        #expect(Self.next(of: "Hessen", Array(steps.prefix(2))).isEmpty)
        #expect(Self.next(of: "Hessen", steps) == ["Hessen": "Fulda"])
    }

    @Test func anotherAlbumIsNotTheSame() {
        let region = Self.place("Hessen", Self.photos(0..<100))
        // Two towns, neither with almost all of it; a town with many more photos; a trip; one decided on itself.
        #expect(Self.next(of: "Hessen", [[region], [Self.place("Fulda", Self.photos(0..<60)), Self.place("Kassel", Self.photos(60..<100))]]).isEmpty)
        #expect(Self.next(of: "Hessen", [[region], [Self.place("Fulda", Self.photos(0..<300))]]).isEmpty)
        #expect(Self.next(of: "Hessen", [[region], [Self.place("Fulda", Self.photos(0..<100), .trip)]]).isEmpty)
        #expect(Self.next(of: "Hessen", [[region], [Self.place("Fulda", Self.photos(0..<100))]], decided: "Fulda").isEmpty)
        // The country is still there with its photos, beside its only town: "Nicht jetzt" was said of the country.
        let country = Self.place("Island", Self.photos(0..<100), .placeCollection(.country)), town = Self.place("Akureyri", Self.photos(0..<100))
        #expect(Self.next(of: "Island", [[country], [country, town]]).isEmpty)
        // A trip is known by its photos, not by its name.
        #expect(Self.next(of: "Reise", [[Self.place("Reise", Self.photos(0..<100), .trip)], [town]]).isEmpty)
    }

    /// Two decided ones become one: the chosen one first. The same for every order of the suggestions.
    @Test func oneForOne() {
        var places = DecidedPlaces()
        let both = [Self.place("a", Self.photos(0..<100)), Self.place("b", Self.photos(0..<100), .frequentPlace)]
        places.note(both, decided: Self.ids("a", "b"), library: Self.everything)
        let one = Self.place("Fulda", Self.photos(0..<100)), two = Self.place("Eisenach", Self.photos(0..<98))
        #expect(Self.said(places.successors(among: [one], decided: Self.ids("a", "b"), first: Self.ids("b"))) == ["b": "Fulda"])
        #expect(Self.said(places.successors(among: [one, two], decided: Self.ids("a", "b"), first: Self.ids())) == ["a": "Fulda", "b": "Eisenach"])
        #expect(Self.said(places.successors(among: [two, one], decided: Self.ids("a", "b"), first: Self.ids())) == ["a": "Fulda", "b": "Eisenach"])
    }

    /// "Nicht jetzt" of "Hessen" is Fulda's now, and still stored of "Hessen" too. The next journey there begins as "Hessen" with other
    /// photos: nobody said no to Kassel. Fulda itself goes on under another name; and set back, "Hessen" is like any other.
    @Test func goneOnItIsNotSaidOfTheNextPhotos() throws {
        var places = DecidedPlaces()
        let both = Self.ids("Hessen", "Fulda"), town = Self.place("Fulda", Self.photos(0..<100))
        places.note([Self.place("Hessen", Self.photos(0..<100))], decided: [Self.region], library: Self.everything)
        places.goOn(Self.region, as: town)
        #expect(Set(places.photos.keys) == [Self.town] && places.goneOn == [Self.region])
        #expect(try JSONDecoder().decode(DecidedPlaces.self, from: JSONEncoder().encode(places)) == places)
        let next = Self.place("Hessen", Self.photos(300..<350)), kassel = Self.place("Kassel", Self.photos(300..<350))
        places.note([town, next], decided: both, library: Self.everything)
        #expect(places.successors(among: [town, kassel], decided: both, first: []).isEmpty)
        let often = Self.place("Oft", Self.photos(0..<98), .frequentPlace)
        #expect(Self.said(places.successors(among: [often, kassel], decided: both, first: [])) == ["Fulda": "Oft"])
        // Set back, then decided anew.
        places.note([town, next], decided: [Self.town], library: Self.everything)
        #expect(places.goneOn.isEmpty)
        places.note([town, next], decided: both, library: Self.everything)
        #expect(Self.said(places.successors(among: [town, kassel], decided: both, first: [])) == ["Hessen": "Kassel"])
        places.note([], decided: [], library: Self.everything)
        #expect(places.isEmpty)
    }

    @Test func onlyWhatIsDecidedAndStillThereIsKept() throws {
        var places = DecidedPlaces()
        let region = Self.place("Hessen", Self.photos(0..<100))
        places.note([region, Self.place("Rom", Self.photos(200..<300))], decided: [Self.region], library: Self.photos(0..<90))
        #expect(Set(places.photos.keys) == [Self.region] && places.photos[Self.region]?.ever == Self.photos(0..<90))
        #expect(try JSONDecoder().decode(DecidedPlaces.self, from: JSONEncoder().encode(places)) == places)
        var gone = places
        gone.forget(Self.region)
        #expect(gone.photos.isEmpty)
        // Set back by the user, or none of its photos left.
        gone = places
        gone.note([region], decided: [], library: Self.everything)
        #expect(gone.photos.isEmpty)
        places.note([], decided: [Self.region], library: Self.photos(500..<600))
        #expect(places.photos.isEmpty)
    }

    @Test func theDecisionAndTheNameGoOn() {
        let place = RenamedPlace(before: Self.region, now: Self.town), (region, town) = (Self.region, Self.town)
        func after(_ decisions: [AlbumistID: ProposalDecision], _ titles: [AlbumistID: String]) -> ([AlbumistID: ProposalDecision], [AlbumistID: String]) {
            var (decisions, titles) = (decisions, titles)
            place.goOn(decisions: &decisions, titles: &titles)
            return (decisions, titles)
        }
        let made = ProposalDecision.createNew(title: nil, folderPath: nil)
        #expect(after([region: made], [region: "Familie"]) == ([town: made], [town: "Familie"]))
        #expect(after([region: .reject, town: .undecided], [:]).0 == [town: .reject])
        // What the user said of the new one itself, and "Ergänzen", which is about one album of theirs.
        #expect(after([region: .reject, town: made], [region: "a", town: "b"]) == ([region: .reject, town: made], [region: "a", town: "b"]))
        #expect(after([region: .extendExisting("album")], [:]).0 == [region: .extendExisting("album")])
    }

    @Test func whatIsStoredBesideTheDecisionsGoesOn() {
        let place = RenamedPlace(before: Self.region, now: Self.town), (region, town) = (Self.region, Self.town)
        let photo = AssetID("p1"), album = CollectionID("album")
        let said = [
            UserOverride(scope: .source(region), decision: .rejectProposal), UserOverride(scope: .source(region), decision: .doNotRecreateAlbum),
            UserOverride(scope: .assetInSource(photo, region), decision: .neverAdd),
            UserOverride(scope: .albumForSource(album, region), decision: .notMatchingAlbum),
            UserOverride(scope: .source(AlbumistID("Rom")), decision: .rejectProposal), UserOverride(scope: .asset(photo), decision: .ignoreAsset),
        ]
        let more = place.goOn(said), all = OverrideSet(more)
        #expect(more.count == 4 && Set(more.map(\.id)).isDisjoint(with: said.map(\.id)))
        #expect(all.isRejected(town) && all.mustNotRecreate(town) && all.isRejectedMatch(album, for: town) && !all.mayAdd(photo, toSource: town))
        #expect(place.goOn(said + more).isEmpty, "each only once")
    }
}
