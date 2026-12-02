import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// Fuchs' iPhone, 2.12.2026 (I-10): the card after a change of the home said "Zuhause geändert",
/// then counts and the names of the suggestions that went ("10 Vorschläge passen nicht mehr und
/// sind weggefallen. …"): "kein Deutsch", "unverständlich und zu lang".
/// Now "Dein Zuhause wurde geändert" and one short line (`HomeChangeNotice.line`), always with
/// the albums in Photos staying as they are. Test gap: no test looked at what the card says.
@Suite("The card after a change of the home says one short line (I-10)")
struct HomeChangeCardLineTests {
    static func notice(removed: Int, added: Int, held: Int) -> HomeChangeNotice {
        var notice = HomeChangeNotice(shownBefore: [:], knownBefore: [],
                                      after: ProposalSnapshot(generatedAt: Date(timeIntervalSince1970: 0), scope: .all, proposals: [],
                                                              matches: [:], matcherVersion: 1),
                                      held: [], date: Date(timeIntervalSince1970: 0))
        notice.removed = removed
        notice.added = added
        notice.held = held
        return notice
    }

    @Test(arguments: [
        (1, 0, 0, HomeChangeNotice.Line.adjusted), (0, 3, 0, .adjusted), (10, 3, 0, .adjusted),
        (10, 1, 1, .adjustedKeepingTheChoice), (0, 2, 4, .adjustedKeepingTheChoice),
        (0, 0, 1, .choiceKept),
    ])
    func theLineFollowsWhatChanged(removed: Int, added: Int, held: Int, line: HomeChangeNotice.Line) {
        let notice = Self.notice(removed: removed, added: added, held: held)
        #expect(!notice.isEmpty)
        #expect(notice.line == line)
    }

    /// The card's words, read from the app's source (Linux does not build the app): the title in
    /// Fuchs' words, one line for each case, no count and no name of a suggestion.
    @Test func theCardSaysItInOneLine() throws {
        let code = AppSource.code(try AppSource.read("App/Albumist/Views/HomeSettingsView.swift"), keepStrings: true)
        let body = try #require(AppSource.body(of: ["struct HomeChangeCard", "var body"], in: code))
        #expect(body.contains("Label(\"Dein Zuhause wurde geändert\", systemImage: \"house\")"))
        #expect(!body.contains("\"Zuhause geändert\""))
        #expect(body.contains("switch notice.line {"))
        #expect(body.contains("case .adjusted: Text(\"Die Vorschläge sind angepasst. Deine Alben bleiben, wie sie sind.\")"))
        #expect(body.contains("case .adjustedKeepingTheChoice: Text(\"Die Vorschläge sind angepasst, deine Auswahl bleibt."
                              + " Deine Alben bleiben, wie sie sind.\")"))
        #expect(body.contains("case .choiceKept: Text(\"Deine Auswahl und deine Alben bleiben, wie sie sind.\")"))
        for counted in ["notice.removed", "notice.added", "notice.held", "removedTitles"] {
            #expect(!body.contains(counted), "the card names \(counted) again")
        }
    }
}
