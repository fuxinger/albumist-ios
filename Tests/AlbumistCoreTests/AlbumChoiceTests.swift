import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Fuchs' iPhone, 2.12.2026 (I-03): in "Anpassen" a tap on "Neues Album wählen" "bringt nichts",
/// and the sheet was "unverständlich". The button stored the choice and closed the sheet; was it
/// the choice already, nothing changed that he could see. Now the sheet shows the choice with a
/// check mark from the start, a tap moves it, "Fertig" takes it, and a look without a change
/// decides nothing (`AlbumChoice`). Test gap: no test opened "Anpassen" or knew what it starts on.
@Suite("Anpassen: where the photos go, with a check mark (I-03)")
struct AlbumChoiceTests {
    typealias Card = ProposalCardTextTests

    static let toskana = CollectionID("toskana")
    static let other = CollectionID("urlaub")

    /// A place only the user can name ("Name fehlt").
    static func place() -> AlbumProposal {
        AlbumProposal(id: AlbumistID("place-dahoam"), kind: .frequentPlace, title: "", folderPath: ["Orte"],
                      assetIDs: Card.ids("d", 12), reliability: .likely, requiresUserName: true)
    }

    // MARK: What the sheet opens on

    @Test func aNewAlbumOpensOnTheNewAlbum() {
        let trip = Card.trip()
        #expect(AlbumChoice.current(for: trip, decision: .undecided, match: nil, name: nil) == .newAlbum)
        #expect(AlbumChoice.current(for: trip, decision: .undecided, match: Card.match(trip, .newAlbumRequired), name: nil) == .newAlbum)
    }

    @Test func anAlbumToExtendOpensOnThatAlbum() {
        let florence = Card.florence()
        #expect(AlbumChoice.current(for: florence.proposal, decision: .undecided, match: florence.match, name: nil) == .existing(Self.toskana))
    }

    /// "Stattdessen „Toskana“ ergänzen …": Albumist makes an album of its own and leaves the
    /// similar one alone, so the sheet opens on the new album, and the user moves the check mark.
    @Test func aPossibleMatchOpensOnTheNewAlbum() {
        let florence = Card.florence()
        var possible = florence.match
        possible.status = .possibleMatch
        #expect(AlbumChoice.current(for: florence.proposal, decision: .undecided, match: possible, name: nil) == .newAlbum)
        let change = AlbumChoice.change(from: .init(choice: .newAlbum, name: "Florenz, Mai 2023", shown: .undecided),
                                        to: .existing(Self.toskana), name: "Florenz, Mai 2023", photosAdded: 12)
        #expect(change == AlbumChoice.Change(decision: .extendExisting(Self.toskana), title: nil))
    }

    /// Several albums fit, or none clearly: no check mark, Albumist does not guess, and "Fertig"
    /// waits for a choice.
    @Test func severalAlbumsOpenWithoutAChoice() {
        let florence = Card.florence()
        for status in [MatchStatus.multipleMatches, .ambiguous] {
            var match = florence.match
            match.status = status
            let opened = AlbumChoice.current(for: florence.proposal, decision: .undecided, match: match, name: nil)
            #expect(opened == nil, "\(status)")
            #expect(!AlbumChoice.canFinish(opened, name: "Florenz, Mai 2023"))
            #expect(AlbumChoice.canFinish(.existing(Self.toskana), name: ""))
        }
    }

    @Test func theUsersOwnChoiceIsWhereItOpens() {
        let florence = Card.florence()
        let p = florence.proposal, m = florence.match
        #expect(AlbumChoice.current(for: p, decision: .createNew(title: "Florenz", folderPath: nil), match: m, name: "Florenz") == .newAlbum)
        #expect(AlbumChoice.current(for: p, decision: .extendExisting(Self.other), match: m, name: nil) == .existing(Self.other))
        #expect(AlbumChoice.current(for: p, decision: .keepExisting(Self.toskana), match: m, name: nil) == .existing(Self.toskana))
        // "Nicht jetzt" is no choice of an album: the sheet shows what the button would do.
        #expect(AlbumChoice.current(for: p, decision: .reject, match: m, name: nil) == .existing(Self.toskana))
    }

    @Test func anAlbumThatHoldsEverythingIsWhereItOpens() {
        let trip = Card.trip()
        let complete = Card.match(trip, .alreadyComplete, best: Card.candidate(Self.toskana, "Kyoto", proposal: 16, albumCount: 16, shared: 16))
        #expect(AlbumChoice.current(for: trip, decision: .undecided, match: complete, name: nil) == .existing(Self.toskana))
    }

    /// A place only the user can name: its new album, "Fertig" only with a name.
    @Test func aPlaceToNameOpensOnItsNewAlbumAndWaitsForTheName() {
        let place = Self.place()
        #expect(AlbumChoice.current(for: place, decision: .undecided, match: nil, name: nil) == .newAlbum)
        #expect(AlbumChoice.current(for: place, decision: .undecided, match: nil, name: "Dahoam") == .newAlbum)
        #expect(!AlbumChoice.canFinish(.newAlbum, name: ""))
        #expect(!AlbumChoice.canFinish(.newAlbum, name: "  "))
        #expect(AlbumChoice.canFinish(.newAlbum, name: "Dahoam"))
        let several = Card.match(place, .multipleMatches)
        #expect(AlbumChoice.current(for: place, decision: .undecided, match: several, name: nil) == nil)
    }

    // MARK: What "Fertig" stores

    /// Fuchs' case: "Neues Album" was the choice already. A look at the sheet, or a tap on the
    /// choice it already has, stores nothing.
    /// "Fertig" after the sheet opened on `opened` with `openedName`, showing `shown`, with
    /// `added` photos under the chosen album.
    static func change(_ opened: AlbumChoice?, _ openedName: String, shown: ProposalDecision = .undecided,
                       to choice: AlbumChoice, _ name: String, added: Int = 0) -> AlbumChoice.Change? {
        AlbumChoice.change(from: .init(choice: opened, name: openedName, shown: shown), to: choice, name: name, photosAdded: added)
    }

    @Test func aLookWithoutAChangeStoresNothing() {
        let london = ProposalDecision.createNew(title: "London", folderPath: nil)
        #expect(Self.change(.newAlbum, "London", shown: london, to: .newAlbum, "London") == nil)
        #expect(Self.change(.newAlbum, "London", shown: london, to: .newAlbum, " London ") == nil)
        #expect(Self.change(.existing(Self.toskana), "London", shown: .extendExisting(Self.toskana), to: .existing(Self.toskana), "London 2",
                            added: 12) == nil)
    }

    @Test func aNewNameIsTheNewAlbumsName() {
        let change = Self.change(.newAlbum, "London", to: .newAlbum, " London 2026 ")
        #expect(change == AlbumChoice.Change(decision: .createNew(title: "London 2026", folderPath: nil), title: "London 2026"))
        // Back from an album of the user's to a new one, with the name the field shows.
        let back = Self.change(.existing(Self.toskana), "London", shown: .extendExisting(Self.toskana), to: .newAlbum, "London")
        #expect(back == AlbumChoice.Change(decision: .createNew(title: "London", folderPath: nil), title: "London"))
        // Nothing chosen before ("Album auswählen"): the new album with its name.
        #expect(Self.change(nil, "London", to: .newAlbum, "London")?.decision == .createNew(title: "London", folderPath: nil))
    }

    @Test func aNewAlbumWithoutANameStoresNothing() {
        #expect(Self.change(nil, "", to: .newAlbum, "") == nil)
        #expect(Self.change(.existing(Self.toskana), "", to: .newAlbum, "   ") == nil)
    }

    @Test func anotherAlbumIsExtended() {
        #expect(Self.change(.newAlbum, "London", to: .existing(Self.other), "London", added: 5)
                == AlbumChoice.Change(decision: .extendExisting(Self.other), title: nil))
        // Also when the album it opened on was kept as it was: the other album gets the photos.
        #expect(Self.change(.existing(Self.toskana), "", shown: .keepExisting(Self.toskana), to: .existing(Self.other), "", added: 3)?.decision
                == .extendExisting(Self.other))
    }

    /// The sheet opened on an album of the user's whose decision leaves the suggestion's new
    /// photos out ("Behalten", taken when the album held them all) and says "12 Fotos kommen
    /// dazu" under it: "Fertig" takes that, and the card then says the same. Before, "Fertig"
    /// stored nothing, the card said "Schon in deinem Album", and the 12 never came in (second
    /// check of A101, M-4).
    @Test func anAlbumKeptAsItWasGetsThePhotosTheSheetNames() {
        let florence = Card.florence()
        let p = florence.proposal, m = florence.match
        let kept = ProposalDecision.keepExisting(Self.toskana)
        let opened = AlbumChoice.Opened(for: p, decision: kept, match: m, given: nil, name: "")
        let added = AlbumChoice.photosAdded(to: Self.toskana, proposal: p, match: m, inventory: florence.inventory, removed: [])
        #expect(opened.choice == .existing(Self.toskana))
        #expect(opened.shown == kept)
        #expect(added == 12)
        let change = AlbumChoice.change(from: opened, to: .existing(Self.toskana), name: "", photosAdded: added)
        #expect(change == AlbumChoice.Change(decision: .extendExisting(Self.toskana), title: nil))
        let card = Card.card(p, decision: .extendExisting(Self.toskana), match: m, inventory: florence.inventory, removed: [])
        guard case .addsTo(_, _, let onTheButton) = card.outcome else {
            Issue.record("not an album to extend: \(card.outcome)")
            return
        }
        #expect(onTheButton == 12)
    }

    /// A new name or folder for the album stays, now with the photos; a decision that adds them
    /// already, or nothing to add, stays as it is.
    @Test func aNewNameOrFolderStaysWithThePhotos() {
        let id = Self.toskana
        func stored(_ shown: ProposalDecision, added: Int) -> ProposalDecision? {
            Self.change(.existing(id), "", shown: shown, to: .existing(id), "", added: added)?.decision
        }
        #expect(stored(.renameExisting(id, newTitle: "Toskana 2023", extend: false), added: 12)
                == .renameExisting(id, newTitle: "Toskana 2023", extend: true))
        #expect(stored(.moveExisting(id, folderPath: ["Reisen"], extend: false), added: 12) == .moveExisting(id, folderPath: ["Reisen"], extend: true))
        #expect(stored(.renameExisting(id, newTitle: "Toskana 2023", extend: true), added: 12) == nil)
        #expect(stored(.extendExisting(id), added: 12) == nil)
        #expect(stored(.keepExisting(id), added: 0) == nil)
        // The decision of another album says nothing about this one.
        #expect(stored(.keepExisting(Self.other), added: 12) == nil)
    }

    // MARK: The number under an album

    /// Under the album the sheet says how many photos it gets, the number of "N Fotos ergänzen"
    /// once it is chosen: one place works it out for both.
    @Test func theNumberUnderAnAlbumIsTheButtonsNumber() {
        let florence = Card.florence()
        let p = florence.proposal
        for removed in [Set<AssetID>(), [AssetID("f9")], [AssetID("f0"), AssetID("f12")]] {
            let added = AlbumChoice.photosAdded(to: Self.toskana, proposal: p, match: florence.match,
                                                inventory: florence.inventory, removed: removed)
            let card = Card.card(p, decision: .extendExisting(Self.toskana), match: florence.match, inventory: florence.inventory,
                                 removed: removed)
            guard case .addsTo(_, _, let onTheButton) = card.outcome else {
                Issue.record("not an album to extend: \(card.outcome)")
                continue
            }
            #expect(added == onTheButton)
        }
        // 4 of the 16 photos are in "Toskana" already.
        #expect(AlbumChoice.photosAdded(to: Self.toskana, proposal: p, match: florence.match, inventory: florence.inventory, removed: []) == 12)
    }

    @Test func anAlbumThatHoldsEveryPhotoGetsNone() {
        let florence = Card.florence()
        let all = CollectionSnapshot(id: Self.other, title: "Alles", assetIDs: florence.proposal.assetIDs)
        let inventory = CollectionInventory([all])
        #expect(AlbumChoice.photosAdded(to: Self.other, proposal: florence.proposal, match: florence.match, inventory: inventory, removed: []) == 0)
    }
}

/// The sheet as the app builds it, read from its source (Linux does not build the app): a tap on
/// a choice only moves the check mark, "Fertig" stores what changed, the old buttons and their
/// two footers are gone (I-03).
@Suite("Anpassen in the app's source (I-03)")
struct AdjustSheetSourceTests {
    /// The sheet's code, its body, a choice's button and "Fertig".
    struct Sheet {
        var all: String
        var body: String
        var option: String
        var finish: String
    }

    static func sheet() throws -> Sheet {
        let code = AppSource.code(try AppSource.read("App/Albumist/Views/ProposalViews.swift"), keepStrings: true)
        func part(_ name: String) throws -> String {
            try #require(AppSource.body(of: ["struct AdjustProposalView", name], in: code))
        }
        return Sheet(all: try #require(AppSource.body(of: ["struct AdjustProposalView"], in: code)), body: try part("var body"),
                     option: try part("private func option("), finish: try part("private func finish("))
    }

    static func squeezed(_ text: String) -> String { SearchStartingPointsSourceTests.squeezed(text) }

    @Test func theChoicesSayWhereThePhotosGo() throws {
        let body = Self.squeezed(try Self.sheet().body)
        #expect(body.contains("header:{Text(\"WohinsollendieFotos?\")}"))
        #expect(body.contains("option(.newAlbum,Text(\"IneinneuesAlbum\"),detail:Text(\"\\(count)\\(count.formatted())Fotos\")"))
        #expect(body.contains("option(.existing(id),Text(\"IndeinAlbum„\\(albumTitle(id))“\"),detail:added(to:id)"))
        #expect(body.contains("label:{Text(\"IneinanderesAlbum\")}"))
        // The name only while the new album is chosen, right under it and above the albums: below
        // them it was out of sight on the smallest iPhone (second check of A101, K2). Labelled
        // "Name", so a name already in it still reads as a field (round 2, K2).
        let newAlbum = try #require(body.range(of: "option(.newAlbum,"))
        let field = try #require(body.range(of: "ifchoice==.newAlbum{LabeledContent(\"Name\"){TextField(\"NamedesneuenAlbums\",text:$title)"))
        let albums = try #require(body.range(of: "ForEach(albums,"))
        #expect(newAlbum.upperBound <= field.lowerBound && field.upperBound <= albums.lowerBound)
        #expect(!body.contains("header:{Text(\"NamedesneuenAlbums\")}"), "the name in a section of its own below the albums again")
    }

    /// The name is the sheet's own until "Fertig", which writes a new album's name back into the
    /// suggestion's field; "Abbrechen" and a swipe leave that field as it was (second check of
    /// A101, K3: a name typed here stayed there after "Abbrechen").
    @Test func theNameIsTheSheetsOwnUntilFertig() throws {
        let sheet = try Self.sheet()
        let start = Self.squeezed(try #require(AppSource.body(of: "private func start(", in: sheet.all)))
        #expect(start.contains("letgiven=name?.wrappedValue??model.userTitles[proposal.id]"))
        #expect(start.contains("title=given??(proposal.requiresUserName?\"\":ProposalOutcome.newAlbumTitle(proposal,match:match,inventory:model.inventory))"))
        let finish = Self.squeezed(sheet.finish)
        #expect(finish.contains("iflettitle=change.title{name?.wrappedValue=titlemodel.setUserTitle(title,for:proposal)}"))
        let all = Self.squeezed(sheet.all)
        #expect(all.components(separatedBy: "name?.wrappedValue=").count == 2, "the suggestion's field is written outside \"Fertig\"")
        #expect(!all.contains("name??$"), "the sheet types into the suggestion's field again")
    }

    /// Fuchs' "bringt nichts": a choice closed the sheet. Now a tap moves the check mark, which
    /// VoiceOver hears as selected, and only "Fertig" and "Abbrechen" close it.
    @Test func aTapMovesTheCheckMarkAndFertigTakesIt() throws {
        let sheet = try Self.sheet()
        let option = Self.squeezed(sheet.option)
        #expect(option.contains("choice=option"))
        #expect(option.contains("Image(systemName:\"checkmark\")"))
        #expect(option.contains(".opacity(chosen?1:0)"))
        #expect(option.contains(".accessibilityAddTraits(chosen?.isSelected:[])"))
        #expect(!option.contains("dismiss()"), "a choice closes the sheet again")
        #expect(!option.contains("setDecision"), "a choice is stored before \"Fertig\" again")
        let body = Self.squeezed(sheet.body)
        #expect(body.contains("ToolbarItem(placement:.confirmationAction){Button(\"Fertig\",action:finish)"
                              + ".disabled(!AlbumChoice.canFinish(choice,name:title))"))
        #expect(body.contains("ToolbarItem(placement:.cancellationAction){Button(\"Abbrechen\"){dismiss()}.accessibilityIdentifier(\"adjust.cancel\")}"))
        let finish = Self.squeezed(sheet.finish)
        #expect(finish.contains("AlbumChoice.change(from:opened,to:choice,name:title,photosAdded:photosAdded(with:choice))"))
        let start = Self.squeezed(try #require(AppSource.body(of: "private func start(", in: sheet.all)))
        #expect(start.contains("opened=AlbumChoice.Opened(for:proposal,decision:model.decision(for:proposal),match:match,given:given,name:title)"
                               + "choice=opened.choice"))
        #expect(AppSource.callSites(of: "setDecision(", in: sheet.all).count == 1, "the decision is stored outside \"Fertig\"")
    }

    @Test func theOldButtonsAndFootersAreGone() throws {
        let all = try Self.sheet().all
        for old in ["Neues Album wählen", "Angelegt wird erst", "Ergänzt wird erst", "Vorhandenes Album ergänzen", "Anderes Album wählen"] {
            #expect(!all.contains(old), "\(old)")
        }
        #expect(!all.contains("footer:"), "a footer under the choices again")
    }

    /// The sheet starts once: back from the list of all albums, the pick keeps its check mark.
    @Test func theListOfAllAlbumsGoesBackWithThePick() throws {
        let sheet = try Self.sheet()
        let start = Self.squeezed(try #require(AppSource.body(of: "private func start(", in: sheet.all)))
        #expect(start.hasPrefix("{guard!startedelse{return}started=true"))
        #expect(Self.squeezed(sheet.body).contains("AlbumPickerView(excluded:Set(albums)){idinother=idchoice=.existing(id)}"))
        let code = AppSource.code(try AppSource.read("App/Albumist/Views/ProposalViews.swift"), keepStrings: true)
        let picker = Self.squeezed(try #require(AppSource.body(of: ["struct AlbumPickerView", "var body"], in: code)))
        #expect(picker.contains("onPick(album.id)dismiss()"))
    }
}
