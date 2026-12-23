import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Point 16 of E30-90 (Fuchs 17.12.2026: „Ein eigenes Album mit gleichem Namen wird nur ergänzt, wenn es schon Fotos dieser
/// Reise enthält; sonst entsteht ein neues Album mit dem Zeitraum im Namen.“) with the details of E30-92 (T3-F1 to F6).
/// The cases C1 to C25 and what is right in each were worked out from Fuchs' words before this was built (A159, T3).
@Suite("An album of the same name")
struct SameNameAlbumTests {
    static func ids(_ prefix: String, _ range: ClosedRange<Int>) -> Set<AssetID> { Set(range.map { AssetID("\(prefix)\($0)") }) }

    static func photo(_ id: String, _ day: String) -> AssetFacts {
        AssetFacts(asset: AssetSnapshot(id: AssetID(id), creationDate: Fixture.date(day)))
    }

    /// The country of two trips, p1–p15 from 5.5.2019 on and p16–p30 up to 15.9.2024.
    static let portugal = dated(AlbumProposal(id: AlbumistID("land"), kind: .placeCollection(.country), title: "Portugal", folderPath: ["Reisen"],
                                              assetIDs: ids("p", 1...30), reliability: .certain),
                                (1...15).map { photo("p\($0)", "2019-05-05") } + (16...30).map { photo("p\($0)", "2024-09-15") })
    /// A trip of 10.–12.5.2024 with four photos that only may belong to it.
    static let lisbon: AlbumProposal = {
        let start = Fixture.date("2024-05-10"), end = Fixture.date("2024-05-12")
        let formatter = DateRangeFormatter(language: .german, timeZone: Fixture.calendar.timeZone)
        return AlbumProposal(id: AlbumistID("reise"), kind: .trip, title: "Lissabon, Mai 2024", folderPath: ["Reisen", "Portugal"],
                             assetIDs: ids("l", 1...12), optionalAssetIDs: ids("v", 1...4),
                             titleDates: ProposalEngine.titleDates(ofTrip: "Lissabon, Mai 2024", start: start, end: end, formatter: formatter))
    }()

    static func dated(_ proposal: AlbumProposal, _ facts: [AssetFacts]) -> AlbumProposal {
        germanEngine().withTitleDates([proposal], facts: facts)[0]
    }

    static func album(_ id: String, _ title: String, _ photos: Set<AssetID>, kind: CollectionKind = .userAlbum) -> CollectionSnapshot {
        CollectionSnapshot(id: CollectionID(id), title: title, kind: kind, assetIDs: photos)
    }

    /// What the plan of what is recommended does, and what the card says it does.
    struct Outcome: Equatable {
        /// The name of the new album, if one is made.
        var new: String?
        /// The photos added, by album (nil: the new one).
        var added: [CollectionID?: Set<AssetID>]
        var unseen: Bool
    }

    static func outcome(_ proposal: AlbumProposal, _ albums: [CollectionSnapshot], overrides: OverrideSet = OverrideSet(),
                        assignments: [AlbumistID: CollectionID] = [:], beside: [AlbumProposal] = []) -> Outcome {
        let inventory = CollectionInventory(albums)
        let match = AlbumMatcher().match([proposal] + beside, against: inventory, overrides: overrides, assignments: assignments)[proposal.id]
        let decision = ProposalDecision.recommended(for: proposal, match: match)
        let plan = OrganizationPlanner(rootFolderTitle: "").makePlan(from: [ConfirmedProposal(proposal: proposal, decision: decision)],
                                                                    inventory: inventory, overrides: overrides)
        var result = Outcome(new: nil, added: [:], unseen: ProposalDecision.isSafeToAcceptUnseen(proposal, match: match))
        for step in plan.steps {
            switch step.operation {
            case .createAlbum(_, let title, _): result.new = title
            case .addAssets(.existing(let id), let assets): result.added[id, default: []].formUnion(assets)
            case .addAssets(.planned, let assets): result.added[nil, default: []].formUnion(assets)
            default: break
            }
        }
        #expect(plan.conflicts.isEmpty, "\(plan.conflicts)")
        let card = ProposalOutcome(proposal: proposal, decision: decision, userTitle: nil, match: match, inventory: inventory, overrides: overrides)
        if case .newAlbum(let title, _) = card { #expect(title == result.new) } else { #expect(result.new == nil) }
        return result
    }

    // MARK: No photo in common

    /// C1, C4, C6c, C8a: whatever else is in the albums of the name, how many there are and how the name is written.
    @Test(arguments: [[album("u", "Portugal", ids("z", 1...40))], [album("u", "Portugal", [])], [album("u", " portugal ", ids("z", 1...40))],
                      [album("u", "Portugal", ids("z", 1...10)), album("w", "Portugal", ids("z", 11...15))]])
    func anAlbumWithoutAPhotoOfThePlaceStaysAsItIs(albums: [CollectionSnapshot]) {
        #expect(Self.outcome(Self.portugal, albums) == .init(new: "Portugal 2019–2024", added: [nil: Self.ids("p", 1...30)], unseen: true))
    }

    /// C5, C7, C8c: a trip says its days in place of its month, also when the other album lies in another folder.
    @Test(arguments: ["Lissabon, Mai 2024", "Lissabón, mai 2024"], [nil, "privat"])
    func aTripBesideAnotherAlbumOfItsNameSaysItsDays(name: String, folder: String?) {
        var other = Self.album("u", name, Self.ids("y", 1...8))
        other.parentID = folder.map { CollectionID($0) }
        let folders = folder.map { [CollectionSnapshot(id: CollectionID($0), title: "Privat", kind: .folder, childIDs: ["u"])] } ?? []
        #expect(Self.outcome(Self.lisbon, folders + [other]) == .init(new: "Lissabon, 10.–12. Mai 2024", added: [nil: Self.ids("l", 1...12)], unseen: true))
    }

    /// C22: photos that only may belong to the trip make no album the trip's.
    @Test func onlyMaybePhotosInCommonAreNone() {
        let other = Self.album("u", "Lissabon, Mai 2024", Self.ids("v", 1...4).union(Self.ids("y", 1...2)))
        #expect(Self.outcome(Self.lisbon, [other]).new == "Lissabon, 10.–12. Mai 2024")
    }

    /// C9a: shared or smart, it cannot be the album; the new one still gets a name of its own.
    @Test(arguments: [CollectionKind.restrictedAlbum, .smartAlbum])
    func anAlbumThatCannotBeFilledKeepsItsNameToo(kind: CollectionKind) {
        #expect(Self.outcome(Self.portugal, [Self.album("u", "Portugal", Self.ids("p", 1...10), kind: kind)]).new == "Portugal 2019–2024")
    }

    /// C10: the user said it does not fit.
    @Test func anAlbumTheUserRejectedKeepsItsNameToo() {
        let rejected = OverrideSet([UserOverride(scope: .albumForSource("u", Self.portugal.id), decision: .notMatchingAlbum)])
        let own = Self.album("u", "Portugal", Self.ids("p", 1...10).union(Self.ids("z", 1...5)))
        let outcome = Self.outcome(Self.portugal, [own], overrides: rejected)
        // Shares photos with it: seen by the user before it is made (second check, K4).
        #expect(outcome == .init(new: "Portugal 2019–2024", added: [nil: Self.ids("p", 1...30)], unseen: false))
    }

    /// C11a: the album Albumist made for another suggestion of the name.
    @Test func theAlbumOfAnotherSuggestionKeepsItsName() {
        let other = AlbumProposal(id: AlbumistID("other"), kind: .frequentPlace, title: "Portugal",
                                  assetIDs: Self.ids("h", 1...20).union(Self.ids("p", 1...10)))
        let made = Self.album("made", "Portugal", other.assetIDs)
        let outcome = Self.outcome(Self.portugal, [made], assignments: [other.id: "made"], beside: [other])
        // Shares photos with it: seen by the user before it is made (second check, K4).
        #expect(outcome == .init(new: "Portugal 2019–2024", added: [nil: Self.ids("p", 1...30)], unseen: false))
    }

    /// C24 and one more: the name with the years is taken too, then the one with the months, then every one.
    @Test func aTakenNameWithItsPeriodGetsAFinerOne() {
        let names = ["Portugal", "Portugal 2019–2024", "Portugal, Mai 2019 – September 2024", "Portugal, 5. Mai 2019 – 15. September 2024",
                     "Portugal 2019–2024 (2)", "Portugal 2019–2024 (3)"]
        for (count, name) in names.dropFirst().enumerated() {
            let albums = names.prefix(count + 1).enumerated().map { Self.album("u\($0)", $1, Self.ids("z", 1...20)) }
            #expect(Self.outcome(Self.portugal, albums).new == name)
        }
    }

    // MARK: A photo in common, or no album of the name

    /// C2, C3, C6, C8b: one photo is enough, also under another spelling, and of two albums the one with more.
    @Test func anAlbumWithAPhotoOfThePlaceIsFilled() {
        let one = Self.outcome(Self.portugal, [Self.album("u", "PORTUGAL", Self.ids("p", 5...5).union(Self.ids("x", 1...39)))])
        #expect(one == .init(new: nil, added: ["u": Self.ids("p", 1...30).subtracting(Self.ids("p", 5...5))], unseen: false))
        #expect(Self.outcome(Self.portugal, [Self.album("u", "Portugal", Self.ids("p", 1...30))]) == .init(new: nil, added: [:], unseen: false))
        let two = [Self.album("u", "Portugal", Self.ids("z", 1...10)), Self.album("w", "Portugal", Self.ids("p", 1...3).union(Self.ids("z", 11...15)))]
        #expect(Self.outcome(Self.portugal, two) == .init(new: nil, added: ["w": Self.ids("p", 4...30)], unseen: false))
        // C6b: exactly alike, the user picks.
        let alike = Self.outcome(Self.portugal, [Self.album("u", "Portugal", Self.ids("p", 10...12)), Self.album("w", "Portugal", Self.ids("p", 1...3))])
        #expect(alike == .init(new: nil, added: [:], unseen: false))
    }

    /// C21: another album that holds the whole place is its album, whatever the one of the name holds.
    @Test func theAlbumThatHoldsAllOfItStaysItsAlbum() {
        for stray in [Self.ids("p", 1...1).union(Self.ids("x", 1...9)), Self.ids("x", 1...9), []] {
            let albums = [Self.album("u", "Portugal", stray), Self.album("w", "Unsere Portugal-Reisen", Self.ids("p", 1...30))]
            #expect(Self.outcome(Self.portugal, albums) == .init(new: nil, added: [:], unseen: false), "\(stray.count)")
        }
    }

    /// C15, C25: without an album of the name the title stays; a folder has no say.
    @Test func withoutAnAlbumOfTheNameTheTitleStays() {
        let folder = CollectionSnapshot(id: "f", title: "Portugal", kind: .folder)
        #expect(Self.outcome(Self.portugal, [folder, Self.album("u", "Porto", Self.ids("z", 1...5))]).new == "Portugal")
        #expect(Self.outcome(Self.lisbon, [Self.album("u", "Lissabon", Self.ids("z", 1...5))]).new == "Lissabon, Mai 2024")
    }

    // MARK: Afterwards

    /// C18: the new album is the suggestion's, in the next analysis and after the user put a photo into the other one; no third
    /// album. With and without what Albumist remembers of it.
    @Test(arguments: [true, false])
    func theNextAnalysisMakesNoThirdAlbum(remembered: Bool) {
        let made = Self.album("made", "Portugal 2019–2024", Self.ids("p", 1...30))
        for own in [Self.ids("z", 1...40), Self.ids("z", 1...40).union(Self.ids("p", 1...1))] {
            let outcome = Self.outcome(Self.portugal, [Self.album("u", "Portugal", own), made],
                                       assignments: remembered ? [Self.portugal.id: "made"] : [:])
            #expect(outcome == .init(new: nil, added: [:], unseen: false))
        }
    }

    /// C17: undo takes the new album away again; the other one is the same before, during and after.
    @Test func undoLeavesTheOtherAlbumAlone() async throws {
        let own = Self.album("u", "Portugal", Self.ids("z", 1...40))
        let library = InMemoryPhotoLibrary(assets: Self.ids("p", 1...30).union(own.assetIDs), collections: [own])
        let before = try await library.currentInventory()
        var plan = OrganizationPlanner(rootFolderTitle: "").makePlan(
            from: [ConfirmedProposal(proposal: Self.portugal, decision: .createNew(title: nil, folderPath: nil))], inventory: before)
        plan.confirmedAt = Date()
        plan.status = .confirmed
        let done = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        let after = try await library.currentInventory()
        #expect(done.status == .completed && after["u"] == before["u"])
        #expect(after.albums.map(\.title).sorted() == ["Portugal", "Portugal 2019–2024"])
        var undo = UndoPlanner().undoPlan(for: done, albums: ManagedAlbumTracker().record(done, into: [], inventory: after), current: after, earlierUndos: [])
        undo.confirmedAt = Date()
        undo.status = .confirmed
        #expect(try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(undo).status == .completed)
        let end = try await library.currentInventory()
        #expect(end.albums.map(\.id) == ["u"] && end["u"] == before["u"])
    }

    // MARK: The user's word

    /// C19a: „ergänzen“ chosen under the old rule and not done yet is open again. C20: an album or a name the user chose stays.
    @Test func whatTheUserChoseStaysAndTheOldRecommendationIsOpenAgain() throws {
        let own = Self.album("u", "Portugal", Self.ids("z", 1...40)), inventory = CollectionInventory([own])
        let matches = AlbumMatcher().match([Self.portugal], against: inventory)
        #expect(ProposalDecision.uncertainExtensions([Self.portugal.id: .extendExisting("u")], proposals: [Self.portugal], matches: matches)
                == [Self.portugal.id])
        #expect(AlbumMatcher.version == 8, "saved matches are matched again, so that this happens once")

        func plan(_ decision: ProposalDecision) -> ChangePlan {
            OrganizationPlanner(rootFolderTitle: "").makePlan(from: [ConfirmedProposal(proposal: Self.portugal, decision: decision)], inventory: inventory)
        }
        #expect(plan(.extendExisting("u")).steps.count == 1)
        let typed = plan(.createNew(title: "Portugal", folderPath: nil))
        #expect(QuickCreate.albumTitle(of: typed) == "Portugal")
        let card = ProposalOutcome(proposal: Self.portugal, decision: .createNew(title: nil, folderPath: nil), userTitle: "Portugal",
                                   match: matches[Self.portugal.id], inventory: inventory)
        #expect(card == .newAlbum(title: "Portugal", folderPath: ["Reisen"]))
    }

    /// Two suggestions of one name, planned together beside an album of it: two new names, nothing that blocks the plan.
    @Test func twoNewAlbumsOfOnePlanNeverShareAName() {
        var second = Self.portugal
        second.id = AlbumistID("second")
        let items = [Self.portugal, second].map { ConfirmedProposal(proposal: $0, decision: .createNew(title: nil, folderPath: nil)) }
        let plan = OrganizationPlanner(rootFolderTitle: "").makePlan(from: items, inventory: CollectionInventory([Self.album("u", "Portugal", [])]))
        let titles = plan.steps.compactMap { if case .createAlbum(_, let title, _) = $0.operation { title } else { nil } }
        #expect(Set(titles) == ["Portugal 2019–2024", "Portugal, Mai 2019 – September 2024"] && titles.count == 2)
        #expect(!plan.conflicts.contains { $0.isBlocking })
        // From two areas, without an album of the name: the first keeps it (second check, K1).
        second.folderPath = ["Orte"]
        let areas = [Self.portugal, second].map { ConfirmedProposal(proposal: $0, decision: .createNew(title: nil, folderPath: nil)) }
        let names = OrganizationPlanner.newAlbumTitles(areas, inventory: CollectionInventory())
        #expect(names == [Self.portugal.id: "Portugal", second.id: "Portugal 2019–2024"])
    }

    /// The card asks for one name at a time, the plan reads all of them: the same answer.
    @Test func oneNameAskedIsAmongAllNames() {
        let titles = ["Rom 2024–2025", " ROM, 2024 2025", "Rom", "Köln (2)", "Koln 2", "Straße", "Strasse 7", "2024", ""]
        let inventory = CollectionInventory(titles.enumerated().map { Self.album("u\($0.offset)", $0.element, []) }
            + [CollectionSnapshot(id: "f", title: "Ordner", kind: .folder)])
        for title in titles + ["Rom 2024–2026", "Rom 2025–2024", "köln 2", "strasse", "Straße 7", "Ordner", "Paris"] {
            let name = AlbumTitle.normalized(title)
            #expect(inventory.hasAlbum(named: name) == inventory.albumNames.contains(name), "\(title)")
        }
    }
}
