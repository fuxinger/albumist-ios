import Foundation
import Testing
import AlbumistTestSupport

/// What a row of the receipt "Änderungen" says beside its album (`ReceiptAlbumRow` in
/// `PlanReceiptView`). The view runs only on a Mac; the guard reads its code.
@Suite("Change receipt: an album's row")
struct ReceiptAlbumRowTests {
    static func row() throws -> String {
        let source = try AppSource.read("App/Albumist/Views/PlanReceiptView.swift")
        let row = try #require(AppSource.body(of: "private struct ReceiptAlbumRow", in: source), "no ReceiptAlbumRow")
        return AppSource.code(row, keepStrings: true)
    }

    /// A new album says "Neu" and how many photos it holds, "16 Fotos", as the preview says it
    /// before (`PlanReviewView`): "+16 Fotos" beside "Neu" read as photos added to an album that
    /// was there (screenshots of UI run 44852630315, polish list point 3). Photos added to an
    /// album that was there keep their "+", photos taken out their "−".
    @Test func aNewAlbumSaysHowManyPhotosItHolds() throws {
        let row = try Self.row()
        let unsigned = #"Text("\(album.added) \(album.added.formatted()) Fotos")"#
        let signed = #"Text("+\(album.added) \(album.added.formatted()) Fotos")"#
        let at = try #require(row.range(of: unsigned), "a new album does not say its count without a sign")
        #expect(row[..<at.lowerBound].suffix(160).contains("if album.change == .created {"),
                "the count without a sign is not for a new album only")
        #expect(row.contains(signed), "photos added to an album that was there lost their \"+\"")
        #expect(row.contains(#"Text("−\(album.removed) \(album.removed.formatted()) Fotos")"#))
    }

    /// An album that was to go and stays for the user's photos says "Behalten", never "Entfernt"
    /// (BEFUNDE Z208, ChatGPT's reference: kept on purpose is no removal and no failure). The
    /// badge asks first; every other album keeps the badge of what the plan did.
    @Test func anAlbumKeptForTheUsersPhotosSaysKept() throws {
        let row = try Self.row()
        let badge = try #require(AppSource.body(of: "private var badge: some View", in: row), "no badge")
        let squeezed = badge.filter { !$0.isWhitespace }
        #expect(squeezed.hasPrefix(#"{ifalbum.kept{"#), "the badge does not ask first whether the album was kept")
        #expect(squeezed.contains(#"Text("Behalten")"#))
        #expect(squeezed.contains("}else{changeBadge}"))
        let change = try #require(AppSource.body(of: "private var changeBadge: some View", in: row), "no changeBadge")
        #expect(change.contains(#"Text("Entfernt")"#) && !change.contains(#"Text("Behalten")"#))
    }
}
