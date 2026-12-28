import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// E30-128 (Z431 a): after a change of the language of album names, new albums go into the folders that are there, by their
/// names in either language. Until then a new trip to Italy made „Trips › Italy“ next to „Reisen › Italien“.
@Suite("New albums in the folders that are there, after a change of the language (E30-128)")
struct KnownFoldersTests {
    static let map = OfflineWorldMapTests.map

    /// Folders and albums by their paths ("Reisen/Italien/Rom"); the last name of each is an album.
    static func photos(_ albums: [String], folders: [String] = []) -> CollectionInventory {
        var made: [String: CollectionSnapshot] = [:]
        func add(_ path: ArraySlice<String>, _ kind: CollectionKind) {
            let id = path.joined(separator: "/"), parent = path.dropLast()
            guard made[id] == nil else { return }
            if !parent.isEmpty { add(parent, .folder) }
            made[id] = CollectionSnapshot(id: CollectionID(id), title: path.last!, kind: kind,
                                          parentID: parent.isEmpty ? nil : CollectionID(parent.joined(separator: "/")))
        }
        for path in folders { add(path.split(separator: "/").map(String.init)[...], .folder) }
        for path in albums { add(path.split(separator: "/").map(String.init)[...], .userAlbum) }
        return CollectionInventory(Array(made.values))
    }

    static func trip(_ title: String, _ path: [String]) -> ConfirmedProposal {
        ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID("trip-" + title), kind: .trip, title: title, folderPath: path, assetIDs: [AssetID(title)]),
                          decision: .createNew(title: nil, folderPath: nil))
    }

    /// Where the plan makes the new albums ("Reisen/Italien/Naples") and which folders it makes for them.
    static func made(_ items: [ConfirmedProposal], in inventory: CollectionInventory, own: Set<CollectionID>, root: String = "",
                     known: KnownFolders? = nil) -> (albums: [String], folders: [String]) {
        let planner = OrganizationPlanner(rootFolderTitle: root, knownFolders: known ?? KnownFolders(map: map, ownAlbums: own))
        let plan = planner.makePlan(from: items, inventory: inventory)
        var paths: [String: [String]] = [:], albums: [String] = [], folders: [String] = []
        func path(_ parent: FolderRef) -> [String] {
            switch parent {
            case .topLevel: []
            case .existing(let id): inventory.path(of: id) + [inventory[id]!.title]
            case .planned(let key): paths[key]!
            }
        }
        for step in plan.steps {
            if case .createFolder(let key, let title, let parent) = step.operation {
                paths[key] = path(parent) + [title]
                folders.append(paths[key]!.joined(separator: "/"))
            }
            if case .createAlbum(_, let title, let parent) = step.operation { albums.append((path(parent) + [title]).joined(separator: "/")) }
        }
        return (albums.sorted(), folders)
    }

    // MARK: Trips

    @Test func aNewTripGoesIntoTheFolderOfItsCountryInTheOtherLanguage() {
        let german = Self.photos(["Reisen/Italien/Rom, Mai 2025"])
        let there = Self.made([Self.trip("Naples, May 2026", ["Trips", "Italy"])], in: german, own: ["Reisen/Italien/Rom, Mai 2025"])
        #expect(there.albums == ["Reisen/Italien/Naples, May 2026"] && there.folders.isEmpty, "\(there)")
        let english = Self.photos(["Trips/Italy/Rome, May 2025"])
        let back = Self.made([Self.trip("Neapel, Mai 2026", ["Reisen", "Italien"])], in: english, own: ["Trips/Italy/Rome, May 2025"])
        #expect(back.albums == ["Trips/Italy/Neapel, Mai 2026"] && back.folders.isEmpty, "\(back)")
    }

    /// Two trips to a new country, one of them suggested in the old language (held after a change in „Dein Zuhause“): one new
    /// folder, in the folder of the trips that is there.
    @Test func aNewCountryGetsOneFolderBesideTheOthers() {
        let german = Self.photos(["Reisen/Italien/Rom"])
        let made = Self.made([Self.trip("A", ["Trips", "Spain"]), Self.trip("B", ["Reisen", "Spanien"]), Self.trip("C", ["Trips", "Spain"])],
                             in: german, own: ["Reisen/Italien/Rom"])
        #expect(made.albums == ["Reisen/Spain/A", "Reisen/Spain/B", "Reisen/Spain/C"] && made.folders == ["Reisen/Spain"], "\(made)")
        let nothingYet = Self.made([Self.trip("A", ["Trips", "Spain"]), Self.trip("B", ["Reisen", "Spanien"])], in: Self.photos([]), own: [])
        #expect(nothingYet.folders == ["Trips", "Trips/Spain"], "\(nothingYet)")
    }

    /// A folder of the user's own, without an album of Albumist's, is taken only by exactly the name, as ever.
    @Test func aFolderOfTheUsersOwnIsLeftAlone() {
        let own = Self.photos(["Reisen/Italien/Rom", "Orte/Lieblingscafé"], folders: ["Dokumente"])
        for (path, folders) in [(["Trips", "Italy"], ["Trips", "Trips/Italy"]), (["Places"], ["Places"]), (["Documents"], ["Documents"])] {
            let made = Self.made([Self.trip("New", path)], in: own, own: [])
            #expect(made.folders == folders, "\(made)")
        }
        #expect(Self.made([Self.trip("Neu", ["Reisen", "Italien"])], in: own, own: []).folders.isEmpty)
        // Beside Albumist's, a folder of the user's with today's name does not take a new country away from the others.
        let both = Self.photos(["Trips/My trips", "Reisen/Italien/Rom"])
        #expect(Self.made([Self.trip("New", ["Trips", "Spain"])], in: both, own: ["Reisen/Italien/Rom"]).folders == ["Reisen/Spain"])
    }

    /// So is a country's folder of the user's own beside Albumist's: in the other language's trips folder, in today's, and one that only has
    /// a country's name (second check of 23.12.2026, B-1). With an album of Albumist's in it, it is the country's folder.
    @Test func aCountrysFolderOfTheUsersOwnIsLeftAlone() {
        func made(_ path: [String], _ albums: [String], own: Set<CollectionID>) -> [String] {
            Self.made([Self.trip("New", path)], in: Self.photos(albums), own: own).albums
        }
        #expect(made(["Trips", "Italy"], ["Trips/Italien/Mine"], own: []) == ["Trips/Italy/New"])
        #expect(made(["Trips", "Italy"], ["Reisen/Italien/Mine", "Reisen/Spanien/Madrid"], own: ["Reisen/Spanien/Madrid"]) == ["Reisen/Italy/New"])
        #expect(made(["Reisen", "Italien"], ["Reisen/Italy/Mine", "Reisen/Spanien/Madrid"], own: ["Reisen/Spanien/Madrid"]) == ["Reisen/Italien/New"])
        #expect(made(["Reisen", "Georgien"], ["Reisen/Georgia/Atlanta"], own: []) == ["Reisen/Georgien/New"])
        #expect(made(["Reisen", "Georgien"], ["Reisen/Georgia/Tbilisi"], own: ["Reisen/Georgia/Tbilisi"]) == ["Reisen/Georgia/New"])
    }

    /// Both are there already, from before E30-128: a country goes where its folder is, and with both, or neither, to the one of
    /// today's language.
    @Test func withFoldersInBothLanguagesACountryStaysTogether() {
        let own: [String] = ["Reisen/Italien/Rom", "Reisen/Frankreich/Paris", "Trips/Italy/Naples", "Trips/Spain/Madrid"]
        let both = Self.photos(own), ids = Set(own.map { CollectionID($0) })
        for (country, folder) in [("Italy", "Trips/Italy"), ("France", "Reisen/Frankreich"), ("Spain", "Trips/Spain"), ("Greece", "Trips/Greece")] {
            #expect(Self.made([Self.trip("New", ["Trips", country])], in: both, own: ids).albums == [folder + "/New"])
        }
        for (country, folder) in [("Italien", "Reisen/Italien"), ("Spanien", "Trips/Spain"), ("Griechenland", "Reisen/Griechenland")] {
            #expect(Self.made([Self.trip("Neu", ["Reisen", country])], in: both, own: ids).albums == [folder + "/Neu"])
        }
    }

    /// Below the folder the user chose for all of Albumist's albums, and only there.
    @Test func theRootFolderComesFirst() {
        let below = Self.photos(["Fotos/Reisen/Italien/Rom"]), own: Set<CollectionID> = ["Fotos/Reisen/Italien/Rom"]
        let trips = [Self.trip("New", ["Trips", "Italy"])]
        #expect(Self.made(trips, in: below, own: own, root: "Fotos").albums == ["Fotos/Reisen/Italien/New"])
        #expect(Self.made(trips, in: below, own: own).folders == ["Trips", "Trips/Italy"])
        #expect(Self.made(trips, in: below, own: own, root: "Album").folders == ["Album", "Album/Trips", "Album/Trips/Italy"])
        // A root folder is the user's own word: „Trips“ is not „Reisen“.
        #expect(Self.made(trips, in: Self.photos(["Reisen/Rom"]), own: ["Reisen/Rom"], root: "Trips").folders == ["Trips", "Trips/Trips", "Trips/Trips/Italy"])
    }

    // MARK: Every name

    @Test(arguments: OrganizationArea.allCases)
    func theFolderOfAnAreaIsFoundInBothLanguages(area: OrganizationArea) {
        let german = Labels(.german).folder(for: area), english = Labels(.english).folder(for: area)
        for (old, new) in [(german, english), (english, german)] {
            let made = Self.made([Self.trip("New", [new])], in: Self.photos([old + "/Old"]), own: [CollectionID(old + "/Old")])
            #expect(made.albums == [old + "/New"] && made.folders.isEmpty, "\(made)")
        }
        // No other area's folder is taken for it.
        for other in OrganizationArea.allCases where other != area {
            let folder = Labels(.german).folder(for: other)
            let made = Self.made([Self.trip("New", [english])], in: Self.photos([folder + "/Old"]), own: [CollectionID(folder + "/Old")])
            #expect(made.folders == [english], "\(folder): \(made)")
        }
    }

    /// Every country and disputed area the map names: one folder in both languages, and never another country's.
    @Test func everyCountryIsFoundInBothLanguagesAndNoOther() {
        let known = KnownFolders(map: Self.map)
        let countries = Self.map.regions.filter { $0.level == .country }.map { [$0.nameDE, $0.nameEN] } + DisputedAreas.all.map { [$0.nameDE, $0.nameEN] }
        #expect(countries.count > 250)
        var names: [String: Set<String>] = [:]
        for pair in countries {
            let meanings = Set(pair.map { known.meaning(of: $0, level: 1) })
            #expect(meanings.count == 1, "\(pair): \(meanings)")
            names[meanings.first!, default: []].formUnion(pair)
        }
        for (country, names) in names { #expect(names.count <= 2, "\(country): \(names.sorted())") }
        // Only below the area: a year, a region or a town of a country's name is no country.
        #expect(known.meaning(of: "Georgia", level: 1) == "Georgien")
        #expect(known.meaning(of: "Georgia", level: 0) == "Georgia" && known.meaning(of: "Georgia", level: 2) == "Georgia")
        #expect(known.meaning(of: "Trips", level: 1) == "Trips")
    }

    // MARK: The card and the plan

    /// Random folders in both languages, some of them Albumist's: the card names the folder the plan makes the album in, and where
    /// only names of today's language are there, everything is as it was before E30-128 (`exactly`).
    @Test func theCardSaysWhereThePlanPutsIt() {
        var random = SeededRandom(seed: 431), known = KnownFolders(map: Self.map)
        let tops = ["Reisen", "Trips", "Orte", "Places", "Urlaub"], countries = ["Italien", "Italy", "Spanien", "Spain", "Norwegen"]
        var elsewhere = 0
        for number in 0..<3_000 {
            let root = ["", "Fotos"].randomElement(using: &random)!, onlyToday = number % 3 == 0
            func path() -> String {
                let top = tops.filter { !onlyToday || ["Trips", "Places", "Urlaub"].contains($0) }.randomElement(using: &random)!
                let country = countries.filter { !onlyToday || ["Italy", "Spain", "Norwegen"].contains($0) }.randomElement(using: &random)!
                let parts = [[root, root, "", "Fotos", "Reisen"].randomElement(using: &random)!, top, country].filter { !$0.isEmpty }
                return parts.prefix(Int.random(in: 1...6, using: &random)).joined(separator: "/")
            }
            let folders = (0..<Int.random(in: 0...4, using: &random)).map { _ in path() }.filter { !onlyToday || !$0.contains("Reisen") }
            let albums = folders.enumerated().map { "\($1)/Album \($0)" }
            let inventory = Self.photos(albums), own = Set(albums.filter { _ in Bool.random(using: &random) }.map { CollectionID($0) })
            let item = Self.trip("New", [["Trips", "Italy"], ["Trips", "Spain"], ["Places"], ["Trips"]].randomElement(using: &random)!)
            known.ownAlbums = own
            let made = Self.made([item], in: inventory, own: own, root: root, known: known)
            let said = ProposalOutcome(proposal: item.proposal, decision: item.decision, userTitle: nil, match: nil, inventory: inventory,
                                       rootFolderTitle: root, knownFolders: known)
            guard case .newAlbum(let title, let folder) = said else { Issue.record("\(said)"); continue }
            #expect(made.albums == [(folder + [title]).joined(separator: "/")], "\(albums), own \(own), root „\(root)“")
            let asNamed = (root.isEmpty ? [] : [root]) + item.proposal.folderPath
            if onlyToday { #expect(folder == asNamed, "\(albums)") }
            if folder != asNamed { elsewhere += 1 }
            #expect(made.folders == Self.missing(folder, in: inventory), "\(albums), own \(own), root „\(root)“")
        }
        #expect(elsewhere > 300, "\(elsewhere)")
    }

    /// The folders of `path` that are not there, by exactly their names from the top.
    static func missing(_ path: [String], in inventory: CollectionInventory) -> [String] {
        let there = Set(inventory.folders.map { (inventory.path(of: $0.id) + [$0.title]).joined(separator: "/") })
        return path.indices.map { path[...$0].joined(separator: "/") }.filter { !there.contains($0) }
    }

    /// An album moved into a country's folder lies there already when the folder has the other language's name.
    @Test func anAlbumInTheFolderAlreadyIsNotMoved() {
        let inventory = Self.photos(["Reisen/Italien/Rom", "Reisen/Spanien/Madrid"]), known = KnownFolders(map: Self.map, ownAlbums: ["Reisen/Italien/Rom"])
        for (album, folder) in [("Reisen/Italien/Rom", nil), ("Reisen/Spanien/Madrid", ["Reisen", "Italien"])] as [(CollectionID, [String]?)] {
            let title = inventory[album]!.title, decision = ProposalDecision.moveExisting(album, folderPath: ["Trips", "Italy"], extend: false)
            let said = ProposalOutcome(proposal: Self.trip(title, []).proposal, decision: decision, userTitle: nil, match: nil, inventory: inventory,
                                       knownFolders: known)
            #expect(said == folder.map { .moves(album: album, title: title, folderPath: $0) } ?? .alreadyIn(album: album, title: title))
            let plan = OrganizationPlanner(rootFolderTitle: "", knownFolders: known)
                .makePlan(from: [ConfirmedProposal(proposal: Self.trip(title, []).proposal, decision: decision)], inventory: inventory)
            #expect(plan.steps.count == (folder == nil ? 0 : 1), "\(plan.steps)")
        }
    }

    // MARK: The app

    /// Every plan and every card of the app knows the folders: one place makes the planner, and the albums and the map reach it.
    /// Only the test albums of Fuchs' own builds go into a folder of their own, whatever folders there are (`OwnerAlbumTrial`).
    @Test func theAppKnowsTheFoldersForEveryPlanAndCard() throws {
        for path in AppSource.swiftFiles(under: "App/Albumist") where !path.hasSuffix("/OwnerCheck/Core/OwnerAlbumTrial.swift") {
            let source = try AppSource.read(path)
            for function in ["OrganizationPlanner(", "ProposalCardText("] {
                for call in AppSource.calls(of: function, in: source) { #expect(call.contains("knownFolders: knownFolders"), "\(path): \(function)\(call)") }
            }
        }
        let model = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel.swift"))
        #expect(model.contains("var managedAlbums: [ManagedAlbumState] = [] { didSet { knownFolders.ownAlbums = albumistAlbums } }"))
        #expect(model.contains("worldMap = map\n            knownFolders.readCountries(of: map)"))
        #expect(AppSource.calls(of: "OrganizationPlanner(", in: model).count == 1)
    }
}
