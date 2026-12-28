import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A trip has one name in the whole app (A229): the card, the map, the film, the passport, Siri and the search ask `TripName`, by the
/// outcome of the card or, without counting any photo, by the decision. Both must say the same for every decision there is.
@Suite("The one name of a trip")
struct TripNameTests {
    typealias Cards = ProposalCardTextTests

    struct Case: CustomTestStringConvertible {
        var testDescription: String
        var name: String
        var proposal: AlbumProposal = Cards.trip()
        var decision: ProposalDecision?
        var userTitle: String?
        var match: MatchResult?
        var inventory = Cards.withFolder
    }

    static var cases: [Case] {
        let florence = Cards.florence(), f = florence.proposal, m = florence.match, album = florence.inventory
        let vacation = AlbumProposal(id: AlbumistID("cats"), kind: .imageCategory("cat"), title: "Katzen", folderPath: [], assetIDs: Cards.ids("f", 16),
                                     reliability: .certain)
        let cats = Cards.match(vacation, .extendable, best: m.best)
        let nameless = AlbumProposal(id: AlbumistID("n"), kind: .trip, title: "Italien, Mai 2023", folderPath: ["Reisen"],
                                     assetIDs: Cards.ids("n", 9), reliability: .certain)
        return [
            Case(testDescription: "nobody named it", name: "Kyoto, Oktober 2024"),
            Case(testDescription: "the user's name", name: "Kirschblüten", userTitle: "Kirschblüten"),
            Case(testDescription: "a name of spaces is none", name: "Kyoto, Oktober 2024", userTitle: "   "),
            Case(testDescription: "the name chosen for the album", name: "Japan mit Oma", decision: .createNew(title: "Japan mit Oma", folderPath: nil),
                 userTitle: "Japan"),
            Case(testDescription: "in the user's album", name: "Toskana", proposal: f, match: m, inventory: album),
            Case(testDescription: "in the user's album, by hand", name: "Toskana", proposal: f, decision: .extendExisting("toskana"), match: m,
                 inventory: album),
            Case(testDescription: "in the user's album, with a name of its own", name: "Florenz mit Oma", proposal: f, userTitle: "Florenz mit Oma",
                 match: m, inventory: album),
            Case(testDescription: "the album is out of reach", name: "Toskana", proposal: f, match: m),
            Case(testDescription: "a theme keeps its name in the user's album", name: "Katzen", proposal: vacation, match: cats, inventory: album),
            Case(testDescription: "put aside", name: "Kyoto, Oktober 2024", decision: .reject),
            Case(testDescription: "put aside, named before", name: "Kirschblüten", decision: .reject, userTitle: "Kirschblüten"),
            Case(testDescription: "a trip without a place", name: "Italien, Mai 2023", proposal: nameless),
            Case(testDescription: "the album gets another name", name: "Toskana 2023", proposal: f,
                 decision: .merge(target: "toskana", sources: [], title: "Toskana 2023", folderPath: nil), match: m, inventory: album)
        ]
    }

    /// An album over several trips names none of them, also where the user put them there: two trips would have one name everywhere. The
    /// trip that is most of the album has its name.
    @Test(arguments: [true, false]) func anAlbumOverSeveralTripsNamesNone(_ matched: Bool) {
        let rome = AlbumProposal(id: AlbumistID("rom"), kind: .trip, title: "Rom, Mai 2023", folderPath: ["Reisen"], assetIDs: Cards.ids("r", 20))
        let oslo = AlbumProposal(id: AlbumistID("oslo"), kind: .trip, title: "Oslo, August 2024", folderPath: ["Reisen"], assetIDs: Cards.ids("o", 20))
        func names(_ photos: Set<AssetID>) -> [String] {
            let inventory = CollectionInventory([CollectionSnapshot(id: "urlaub", title: "Urlaub", assetIDs: photos)])
            let matches = matched ? AlbumMatcher().match([rome, oslo], against: inventory, assignments: [rome.id: "urlaub", oslo.id: "urlaub"]) : [:]
            return [rome, oslo].map {
                TripName.of($0, decision: .extendExisting("urlaub"), userTitle: nil, match: matches[$0.id], inventory: inventory)
            }
        }
        #expect(names(rome.assetIDs.union(oslo.assetIDs)) == ["Rom, Mai 2023", "Oslo, August 2024"])
        #expect(names(rome.assetIDs.union(oslo.assetIDs.prefix(5))) == ["Urlaub", "Oslo, August 2024"])
    }

    @Test(arguments: cases) func isTheSameByCardAndByDecision(_ c: Case) {
        let card = Cards.card(c.proposal, decision: c.decision, userTitle: c.userTitle, match: c.match, inventory: c.inventory)
        let short = TripName.of(c.proposal, decision: c.decision, userTitle: c.userTitle, match: c.match, inventory: c.inventory)
        #expect(card.title == c.name && short == c.name, "\(card.title) | \(short)")
        // Photos taken out change the numbers, never the name.
        let fewer = Cards.card(c.proposal, decision: c.decision, userTitle: c.userTitle, match: c.match, inventory: c.inventory,
                               removed: Set(c.proposal.assetIDs.prefix(3)))
        #expect(fewer.title == c.name)
    }

    /// No place in the app writes a name of its own beside it: `proposal.title` in a view is the name before anybody named the trip.
    @Test func theAppAsksOnePlace() throws {
        let asked = ["Model/AppModel+Map.swift": "tripNames", "App/TripEntity.swift": "name(of:", "App/AppEntities.swift": "name(of:",
                     "Views/TripWorkshopView.swift": "model.name(of:", "Views/Passport/PassportTrips.swift": "model.name(of:",
                     "Views/Start/StartTravel.swift": "name(as: model.tripNames)", "Map/World/WorldMapData.swift": "tripNames",
                     "Model/AppModel+SelfCheck.swift": "name(of:", "Views/SelfCheck/SelfCheckTripView.swift": "name(of:"]
        for (file, call) in asked {
            #expect(AppSource.code(try AppSource.read("App/Albumist/\(file)")).contains(call), "\(file) writes a name of its own")
        }
        let model = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel+ProposalCard.swift"))
        #expect(model.contains("TripName.of("))
    }
}

/// "Anlegen" makes the album at once, and with it the folders that are missing: the card says so before the tap („Keine stillen
/// Änderungen an der Mediathek“, A229), in the plan's own words, and a plan that makes another folder than named is looked at first.
@Suite("Folders made with a new album")
struct NewFolderHintTests {
    typealias Cards = ProposalCardTextTests
    static let italy = Cards.trip(title: "Rom, Mai 2023", folder: ["Reisen", "Italien"])

    static func folders(_ titles: [String]) -> CollectionInventory {
        var parent: CollectionID?
        return CollectionInventory(titles.map { title in
            let id = CollectionID("folder-\(title)")
            defer { parent = id }
            return CollectionSnapshot(id: id, title: title, kind: .folder, parentID: parent)
        })
    }

    static func plan(_ inventory: CollectionInventory) -> ChangePlan {
        let confirmed = ConfirmedProposal(proposal: italy, decision: .createNew(title: nil, folderPath: nil))
        return OrganizationPlanner(rootFolderTitle: "").makePlan(from: [confirmed], inventory: inventory, overrides: OverrideSet())
    }

    @Test func theCardNamesThemFirst() {
        let none = Cards.card(Self.italy, inventory: Self.folders([])), one = Cards.card(Self.italy, inventory: Self.folders(["Reisen"]))
        #expect(none.newFolders == ["Reisen", "Italien"] && none.subtitle == "Neu: „Reisen › Italien“ · 16 Fotos")
        #expect(one.newFolders == ["Italien"] && one.subtitle == "Neu: Ordner „Italien“ · 16 Fotos")
        #expect(one.accessibilityLabel == "Rom, Mai 2023, Neues Album mit neuem Ordner „Italien“, 16 Fotos")
        #expect(none.spokenStatus == "Neues Album mit neuen Ordnern „Reisen › Italien“, 16 Fotos")
        let there = Cards.card(Self.italy, inventory: Self.folders(["Reisen", "Italien"]))
        #expect(there.newFolders.isEmpty && there.subtitle == "16 Fotos · Neues Album")
        #expect(Cards.card(Self.italy, inventory: Self.folders(["Reisen"]), words: .english).subtitle == "New: folder “Italien” · 16 photos")
        #expect(Cards.card(Self.italy, inventory: Self.folders([]), words: .english).subtitle == "New: “Reisen › Italien” · 16 photos")
    }

    /// Under a name of two lines the card has one line for them: shorter words there, never the cut end of a folder "Anlegen" makes too.
    @Test func aNarrowCardSaysThemShorter() {
        let none = Cards.card(Self.italy, inventory: Self.folders([])), one = Cards.card(Self.italy, inventory: Self.folders(["Reisen"]))
        #expect(none.shorterSubtitles == ["Neu: „Reisen › Italien“", "Album + 2 neue Ordner"])
        #expect(one.shorterSubtitles == ["Neu: Ordner „Italien“", "Neu: „Italien“", "Album + neuer Ordner"])
        #expect(Cards.card(Self.italy, inventory: Self.folders([]), words: .english).shorterSubtitles
            == ["New: “Reisen › Italien”", "Album + 2 new folders"])
        #expect(Cards.card(Self.italy, inventory: Self.folders(["Reisen", "Italien"])).shorterSubtitles.isEmpty)
        let florence = Cards.florence()
        #expect(Cards.card(florence.proposal, match: florence.match, inventory: florence.inventory).shorterSubtitles.isEmpty)
    }

    @Test func thePageNamesThemBesideTheButton() {
        let one = Cards.card(Self.italy, inventory: Self.folders(["Reisen"]))
        #expect(ProposalDetailText.albumState(of: one.outcome, newFolders: one.newFolders)
            == "Noch kein Album in Fotos. Mit dem Album entsteht der Ordner „Italien“.")
        #expect(ProposalDetailText.albumState(of: one.outcome, newFolders: ["Reisen", "Italien"], words: .english)
            == "No album in Photos yet. The folders “Reisen › Italien” are made with it.")
        #expect(ProposalDetailText.albumState(of: one.outcome) == "Noch kein Album in Fotos")
        #expect(ProposalWords.german.withNew(["Italien"]) == "Mit neuem Ordner „Italien“")
        #expect(ProposalWords.german.withNew(["Reisen", "Italien"]) == "Mit neuen Ordnern „Reisen › Italien“")
    }

    /// An album that is there gets no folder, nor does one the plan does not make.
    @Test func onlyANewAlbumHasAny() {
        let florence = Cards.florence()
        #expect(Cards.card(florence.proposal, match: florence.match, inventory: florence.inventory).newFolders.isEmpty)
        #expect(Cards.card(Cards.trip(folder: []), inventory: Self.folders([])).newFolders.isEmpty)
        #expect(Cards.card(Cards.trip(folder: []), inventory: Self.folders([]), root: "Albumist").newFolders == ["Albumist"])
    }

    /// For every state of the folders: what the card names is what the plan makes, in Photos' own names.
    @Test(arguments: [[], ["Reisen"], ["Reisen", "Italien"], ["Trips"], ["Trips", "Italy"]] as [[String]], ["", "Albumist"])
    func areThePlansOwn(_ there: [String], _ root: String) throws {
        let inventory = Self.folders((root.isEmpty ? [] : [root]) + there)
        for decision in [ProposalDecision.createNew(title: nil, folderPath: nil), .createNew(title: "Rom", folderPath: ["Reisen"]),
                         .createNew(title: nil, folderPath: [])] {
            let card = Cards.card(Self.italy, decision: decision, inventory: inventory, root: root)
            let plan = OrganizationPlanner(rootFolderTitle: root).makePlan(from: [ConfirmedProposal(proposal: Self.italy, decision: decision)],
                                                                          inventory: inventory, overrides: OverrideSet())
            #expect(card.newFolders == QuickCreate.newFolders(of: plan), "\(there) \(root) \(decision)")
            #expect(QuickCreate.mayRunWithoutPreview(plan, said: QuickCreate.albumTitle(of: plan), folders: card.newFolders))
        }
    }

    /// The folder went from Photos between the card and the tap: the plan makes it again, and that nobody has read.
    @Test func aFolderNobodyNamedIsLookedAtFirst() {
        let card = Cards.card(Self.italy, inventory: Self.folders(["Reisen", "Italien"]))
        let plan = Self.plan(Self.folders(["Reisen"]))
        #expect(QuickCreate.newFolders(of: plan) == ["Italien"])
        #expect(!QuickCreate.mayRunWithoutPreview(plan, said: QuickCreate.albumTitle(of: plan), folders: card.newFolders))
        // The other way round nothing is made that was not said.
        let less = Self.plan(Self.folders(["Reisen", "Italien"]))
        #expect(QuickCreate.mayRunWithoutPreview(less, said: QuickCreate.albumTitle(of: less), folders: ["Italien"]))
    }

    /// One name said once is not two folders of that name: the root folder „Reisen“ was there when the card said „Reisen“ for the one in it.
    @Test func oneNameSaidOnceIsNotMadeTwice() {
        let trip = Cards.trip(title: "Rom, Mai 2023", folder: ["Reisen"])
        let card = Cards.card(trip, inventory: Self.folders(["Reisen"]), root: "Reisen")
        #expect(card.newFolders == ["Reisen"])
        let plan = OrganizationPlanner(rootFolderTitle: "Reisen")
            .makePlan(from: [ConfirmedProposal(proposal: trip, decision: .createNew(title: nil, folderPath: nil))], inventory: CollectionInventory())
        #expect(QuickCreate.newFolders(of: plan) == ["Reisen", "Reisen"])
        #expect(!QuickCreate.mayRunWithoutPreview(plan, said: QuickCreate.albumTitle(of: plan), folders: card.newFolders))
        #expect(QuickCreate.mayRunWithoutPreview(plan, said: QuickCreate.albumTitle(of: plan), folders: ["Reisen", "Reisen"]))
    }

    /// The banner says it too, but only of what Photos confirmed.
    @Test func theBannerNamesWhatWasMade() throws {
        var plan = QuickCreateTests.confirmed(Self.plan(Self.folders([])))
        #expect(try #require(QuickCreateBanner(plan: plan, proposalID: Self.italy.id)).newFolders.isEmpty)
        for index in plan.steps.indices.prefix(1) { plan.steps[index].state = .succeeded(createdID: "made", verifiedAt: Date()) }
        #expect(try #require(QuickCreateBanner(plan: plan, proposalID: Self.italy.id)).newFolders == ["Reisen"])
    }

    /// Every place with "Anlegen" says it.
    @Test func theAppSaysItEverywhere() throws {
        let menu = AppSource.code(try AppSource.read("App/Albumist/Views/Menus/SuggestionMenuItems.swift"))
        #expect(menu.contains("withNew(card.newFolders)"))
        let page = AppSource.code(try AppSource.read("App/Albumist/Views/ProposalViews.swift"))
        #expect(page.contains("albumState(of: card.outcome, newFolders: card.newFolders, words: model.proposalWords)"))
        #expect(page.contains(".shorterSubtitles(card.shorterSubtitles)"))
        let banner = AppSource.code(try AppSource.read("App/Albumist/Views/Frame/QuickCreateBar.swift"))
        #expect(banner.contains("withNew(banner.newFolders)"))
    }
}
