import Foundation
import Testing
import AlbumistTestSupport

/// Three findings of the full UI run 44862187776 (design waves 1 and 2, 21.11.2026). The views
/// run only on a Mac; the guards read their code.
@Suite("UI run 44862187776: all suggestions, the folder label, the purchase sheet")
struct UIRunFindingsSourceTests {
    private static func squeezed(_ text: String) -> String {
        String(text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.map(Character.init))
    }

    /// The start page's last row said "Alle Vorschläge" and opened the list of every suggestion,
    /// which was titled "Vorschläge" like the start page itself: the screen seemed not to change
    /// (the tap-through sweep: "Row 'Alle Vorschläge …' on Vorschläge did nothing"), and Back
    /// led from "Vorschläge" to "Vorschläge". The list says what the row said, as Photos' and
    /// Settings' pushed screens repeat the row that opened them; one area's list keeps its name.
    /// Since Entwurf A (E30-100) the row is "Weitere Alben": every suggestion but the trips.
    @Test func theListOfEverySuggestionIsTitledAsItsRow() throws {
        let source = AppSource.code(try AppSource.read("App/Albumist/Views/ProposalViews.swift"), keepStrings: true)
        let body = try #require(AppSource.body(of: ["struct ProposalListView", "var body: some View"], in: source), "no ProposalListView.body")
        let squeezed = Self.squeezed(body)
        // While ticking it has no title: between "Auswahl aufheben" and "Fertig" it was cut short (A144, D-11).
        #expect(squeezed.contains(".navigationTitle(selecting?Text(verbatim:\"\"):Text(listTitle))"),
                "the list is not titled by listTitle: \(squeezed.suffix(400))")
        let title = Self.squeezed(try #require(AppSource.body(of: ["struct ProposalListView", "var listTitle: LocalizedStringKey"], in: source),
                                               "no ProposalListView.listTitle"))
        #expect(title.contains("casenil:moreAlbumsWithTrips==nil?\"AlleVorschläge\":\"WeitereAlben\""),
                "the list the row opens is not titled \"Weitere Alben\": \(title)")
        let lists = Self.squeezed(try #require(AppSource.body(of: ["struct ProposalListView", "private func lists("], in: source)))
        #expect(lists.contains("returnmoreAlbumsWithTrips??true||proposal.kind.area!=.trips"), "\(lists)")
        #expect(!body.contains("model.proposals"), "the list draws suggestions `lists(_:)` did not choose")
        // The start page is "Reisen" since draft 1 of A95: the trips' list says the shelf's words, "Deine Reisen", so
        // "Alle anzeigen" of the trips is not "Reisen" to "Reisen" (as "Vorschläge" to "Vorschläge" in UI run 44862187776).
        #expect(title.contains("case.trips:\"DeineReisen\""), "the trips' list has the start page's title \"Reisen\": \(title)")
        #expect(!title.contains("\"Reisen\"") && !title.contains("\"Vorschläge\""), "a list has a start page's title: \(title)")
        // The row that opens it says the same words.
        let start = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartPageCards.swift"), keepStrings: true)
        let row = try #require(AppSource.body(of: "struct StartMoreAlbumsRow", in: start), "no StartMoreAlbumsRow")
        #expect(row.contains("\"Weitere Alben\""), "the start page's row no longer says \"Weitere Alben\"")
        let sections = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartSections.swift"))
        #expect(sections.contains("Navigator.push(.moreAlbums(withTrips: more.withTrips), on: navigator)"))
        // The start page is "Reisen" since draft 1 of A95 (the tab's name and the UI tests' anchor).
        let overview = AppSource.code(try AppSource.read("App/Albumist/Views/OverviewView.swift"), keepStrings: true)
        #expect(Self.squeezed(overview).contains(".navigationTitle(\"Reisen\")"), "the start page lost its title")
    }

    /// "Ordner für neue Alben" in the settings was cut to one line at the largest text size
    /// ("300 pt wide on one line, it needs 493 pt"; the run before showed it on two lines). The
    /// label wraps whatever the row proposes: no line limit of its own or from around it, and as
    /// tall as its lines need.
    @Test func theFolderLabelWrapsAtTheLargestText() throws {
        let source = AppSource.code(try AppSource.read("App/Albumist/Views/SettingsView.swift"), keepStrings: true)
        let squeezed = Self.squeezed(source)
        let label = try #require(squeezed.range(of: "Text(\"OrdnerfürneueAlben\")"), "no folder label in the settings")
        let after = squeezed[label.upperBound...].prefix(260)
        #expect(after.hasPrefix(".lineLimit(nil).fixedSize(horizontal:false,vertical:true)"),
                "the folder label can still be cut to one line: \(after)")
        #expect(after.contains(".accessibilityIdentifier(\"settings.rootFolder.label\")"), "the folder label lost the name the UI test finds it by")
    }

    /// "Anlegen" with the free albums used up asks for the purchase sheet through
    /// `QuickCreateState.purchase`. The tabs read it only inside the sheet's binding, and the
    /// sheet did not come (locked test 8: "Not within 15 s: purchase sheet after Anlegen").
    /// SwiftUI tracks what `body` reads: the tabs read it there, so a new request redraws them.
    @Test func thePurchaseSheetOfAnlegenIsReadInTheTabsBody() throws {
        let source = AppSource.code(try AppSource.read("App/Albumist/Views/RootView.swift"), keepStrings: true)
        let body = try #require(AppSource.body(of: ["struct MainTabs", "var body: some View"], in: source), "no MainTabs.body")
        let squeezed = Self.squeezed(body)
        let read = try #require(squeezed.range(of: "letpurchase=model.quickCreatePurchase"),
                                "the tabs do not read the purchase request in body: \(squeezed.prefix(300))")
        let sheet = try #require(squeezed.range(of: ".sheet(item:Binding(get:{purchase},set:{model.quickCreatePurchase=$0})){requestin"),
                                 "the purchase sheet does not show what body read")
        #expect(read.lowerBound < sheet.lowerBound, "the purchase request is read after the sheet")
        #expect(!squeezed.contains("Binding(get:{model.quickCreatePurchase}"), "the sheet still reads the request only inside its binding")
    }
}
