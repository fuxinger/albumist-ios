import AlbumistCore
import Testing
import UIKit
@testable import Albumist

/// What a card of the suggestions says on its narrowest line.
@MainActor
struct PhotoCardWordsTests {
    /// The new folders on the one line under a name of two lines, on the narrowest card (iPhone SE, two side by side: 145 pt for its texts):
    /// a common way is named whole, and the last words always fit (A229: „Album + Ordner „Reisen ›…“ hid the second folder).
    @Test func theNewFoldersFitTheNarrowestCard() throws {
        let traits = UITraitCollection(preferredContentSizeCategory: .large), room = (375 - 2 * 16 - 12) / 2 - 2 * CardTextMetrics.compactInset
        let font = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: traits)
        func width(_ line: String) -> CGFloat { (line as NSString).size(withAttributes: [.font: font]).width }
        for words in [ProposalWords.german, .english] {
            for path in [["Italien"], ["Reisen", "Italien"], ["Albumist", "Reisen", "Vereinigte Arabische Emirate"]] {
                let trip = AlbumProposal(id: AlbumistID("t"), kind: .trip, title: "Florenz, September 2024", folderPath: path, assetIDs: ["a"],
                                         reliability: .certain)
                let lines = ProposalCardText(proposal: trip, decision: nil, userTitle: nil, match: nil, inventory: CollectionInventory(), words: words)
                    .shorterSubtitles
                let fits = try #require(lines.firstIndex { width($0) <= room }, "\(lines.map(width)) in \(room)")
                print("SCREEN_FACT new folders \(path.count): \(lines.map { Int(width($0)) }) pt in \(Int(room)), line \(fits)")
                if path.count < 3 { #expect(fits < lines.count - 1, "a common way is not named: \(lines.map(width)) in \(room)") }
            }
        }
    }
}
