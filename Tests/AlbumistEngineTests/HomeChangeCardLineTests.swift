import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// Fuchs' iPhone, 2.12.2026 (I-10): the card after a change of the home said "Zuhause geändert",
/// then counts and the names of the suggestions that went ("10 Vorschläge passen nicht mehr und
/// sind weggefallen. …"): "kein Deutsch", "unverständlich und zu lang".
/// Now "Dein Zuhause wurde geändert" and one short sentence (`HomeChangeNotice.line`), always
/// with the albums in Photos staying as they are. Test gap: no test looked at what the card says.
@Suite("The card after a change of the home says one short sentence (I-10)")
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

    /// Two lines of the card on the smallest iPhone at the standard text size: about 311 pt at
    /// 15 pt, some 7.2 pt a character. The first sentences were three lines there (second check
    /// of A101, K7).
    static let twoCardLines = 80

    /// The card's words, read from the app's source (Linux does not build the app): the title in
    /// Fuchs' words, one short sentence for each case, no count and no name of a suggestion.
    @Test func theCardSaysItInOneShortSentence() throws {
        let code = AppSource.code(try AppSource.read("App/Albumist/Views/HomeSettingsView.swift"), keepStrings: true)
        let body = try #require(AppSource.body(of: ["struct HomeChangeCard", "var body"], in: code))
        #expect(body.contains("Label(\"Dein Zuhause wurde geändert\", systemImage: \"house\")"))
        #expect(!body.contains("\"Zuhause geändert\""))
        #expect(body.contains("switch notice.line {"))
        let lines = [
            "case .adjusted: Text(\"Die Vorschläge wurden angepasst. Deine Alben bleiben, wie sie sind.\")",
            "case .adjustedKeepingTheChoice: Text(\"Die Vorschläge wurden angepasst. Deine Auswahl und deine Alben bleiben.\")",
            "case .choiceKept: Text(\"Deine Auswahl und deine Alben bleiben, wie sie sind.\")",
        ]
        for line in lines {
            #expect(body.contains(line), "\(line)")
        }
        // Every sentence of the card as the app has it, not as this test says it.
        let switchBody = try #require(AppSource.body(of: "switch notice.line", in: body))
        let sentences = switchBody.components(separatedBy: "Text(\"").dropFirst().compactMap { $0.components(separatedBy: "\")").first }
        #expect(sentences.count == 3)
        for sentence in sentences {
            #expect(sentence.count <= Self.twoCardLines, "\(sentence.count) characters, more than two lines: \(sentence)")
        }
        for counted in ["notice.removed", "notice.added", "notice.held", "removedTitles"] {
            #expect(!body.contains(counted), "the card names \(counted) again")
        }
    }
}
