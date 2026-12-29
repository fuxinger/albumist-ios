import Foundation
import Testing
@testable import AlbumistCore

/// What the user said of "Hessen" is said of "Fulda" (Z508), also while the app still shows "Hessen".
@Suite("Z508: what was said of a place goes on under its new name")
struct RenamedPlacesTests {
    static let (region, town) = (AlbumistID("Hessen"), AlbumistID("Fulda"))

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
        let more = Array(place.goOn(said, except: []).values), all = OverrideSet(more)
        #expect(more.count == 4 && Set(more.map(\.id)).isDisjoint(with: said.map(\.id)))
        #expect(all.isRejected(town) && all.mustNotRecreate(town) && all.isRejectedMatch(album, for: town) && !all.mayAdd(photo, toSource: town))
        #expect(Set(more.map(\.partOf)) == [nil, said[1].id], "an album that turns up again was deleted for neither (Z678)")
        #expect(UserOverride.withWhatFollowed(from: [said[1].id], in: said + more).count == 2)
        #expect(place.goOn(said + more, except: []).isEmpty, "each only once")
        #expect(place.goOn(said, except: Set(said.map(\.id))).isEmpty, "not again when the user took it back of the new one")
    }

    // MARK: Until the app shows the new set

    static func rejected(_ id: AlbumistID) -> UserOverride { UserOverride(scope: .source(id), decision: .rejectProposal) }

    /// Follows `overrides` and returns what changed; they are as stored after it.
    static func follow(_ sets: inout [RenamedPlaces], _ overrides: inout [UserOverride]) -> RenamedPlaces.Change {
        var change = RenamedPlaces.Change()
        for i in sets.indices { sets[i].follow(&overrides, &change) }
        return change
    }

    @Test func whatWasSaidSinceIsSaidOfBoth() {
        var sets = [RenamedPlaces([RenamedPlace(before: Self.region, now: Self.town)], madeAt: .now)], stored: [UserOverride] = []
        #expect(Self.follow(&sets, &stored) == RenamedPlaces.Change())
        // "Nicht jetzt": the decision hides the new one, nothing has to be made again.
        stored = [Self.rejected(Self.region)]
        let change = Self.follow(&sets, &stored)
        #expect(change.adding.map(\.scope) == [.source(Self.town)] && change.removing.isEmpty && !change.asksForNewSuggestions)
        #expect(stored.count == 2)
        #expect(Self.follow(&sets, &stored) == RenamedPlaces.Change(), "once")
        // A photo taken out is in the new one, as it was made: until others are made.
        let out = UserOverride(scope: .assetInSource("p1", Self.region), decision: .neverAdd)
        stored.append(out)
        #expect(Self.follow(&sets, &stored).asksForNewSuggestions && Self.follow(&sets, &stored).asksForNewSuggestions)
        #expect(!OverrideSet(stored).mayAdd("p1", toSource: Self.town))
        sets[0].isReplaced()
        #expect(!Self.follow(&sets, &stored).asksForNewSuggestions)
        // Taken out before they were made: they know it.
        (sets, stored) = ([RenamedPlaces([RenamedPlace(before: Self.region, now: Self.town)], madeAt: .now, known: [out.id])], [out])
        let known = Self.follow(&sets, &stored)
        #expect(known.adding.count == 1 && !known.asksForNewSuggestions)
    }

    @Test func whatIsTakenBackIsTakenBackOfBoth() throws {
        let place = RenamedPlace(before: Self.region, now: Self.town), said = Self.rejected(Self.region), other = Self.rejected(AlbumistID("Rom"))
        var sets = [RenamedPlaces([place], madeAt: .now, setAside: [Self.town])], stored = [said, other]
        #expect(!Self.follow(&sets, &stored).asksForNewSuggestions, "it is dismissed in the set, as it should be")
        let copy = try #require(stored.last)
        stored.removeAll { $0.id == said.id }
        let change = Self.follow(&sets, &stored)
        #expect(change.removing == [copy.id] && change.adding.isEmpty && change.asksForNewSuggestions)
        #expect(stored == [other])
        // Others were made since without it.
        sets[0].isReplaced()
        #expect(Self.follow(&sets, &stored) == RenamedPlaces.Change())
    }

    /// Taken back of the new one, once the app shows it: "Hessen" is still said no to, and that is not said again of Fulda.
    @Test func whatIsTakenBackOfTheNewOneStaysSo() {
        var sets = [RenamedPlaces([RenamedPlace(before: Self.region, now: Self.town)], madeAt: .now)], stored = [Self.rejected(Self.region)]
        _ = Self.follow(&sets, &stored)
        stored.removeLast()
        #expect(Self.follow(&sets, &stored) == RenamedPlaces.Change() && stored.count == 1)
    }

    /// Two sets the app did not show: it goes from name to name, and back all the way.
    @Test func overSeveralSets() {
        let last = AlbumistID("Petersberg"), said = Self.rejected(Self.region)
        var sets = [RenamedPlaces([RenamedPlace(before: Self.region, now: Self.town)], madeAt: .now),
                    RenamedPlaces([RenamedPlace(before: Self.town, now: last)], madeAt: .now)]
        var stored = [said]
        #expect(Self.follow(&sets, &stored).adding.map(\.scope) == [.source(Self.town), .source(last)])
        var decisions: [AlbumistID: ProposalDecision] = [Self.region: .reject], titles = [Self.region: "Familie"]
        for set in sets { set.goOn(decisions: &decisions, titles: &titles) }
        #expect(decisions == [last: .reject] && titles == [last: "Familie"])
        stored.removeFirst()
        #expect(Self.follow(&sets, &stored).removing.count == 2)
        #expect(stored.isEmpty)
    }
}
