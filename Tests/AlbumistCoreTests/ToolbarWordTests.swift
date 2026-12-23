import Testing
import AlbumistTestSupport

/// A `Label` in a bar shows only its symbol on iOS 27, `.titleAndIcon` or not: on an album's page
/// "Rückgängig" was a bare arrow, seen in the pictures of Mac proof 51239861685 (23.12.2026, A181). Where a
/// button of a bar has to show its word, it is made of the word (`Button("Rückgängig")`).
@Suite("Words on the buttons of a bar")
struct ToolbarWordTests {
    /// The bodies of the bar items in `source` that ask for a label's word beside its symbol.
    private static func hiddenWords(in source: String) -> [String] {
        let end = source.unicodeScalars.count
        return ["ToolbarItem(", "ToolbarItemGroup("].flatMap { item in
            AppSource.callSites(of: item, in: source).compactMap { site in
                guard let range = AppSource.bodyRange(of: item, in: source, within: site.offset..<end) else { return nil }
                let body = String(String.UnicodeScalarView(Array(source.unicodeScalars)[range]))
                return AppSource.code(body).contains(".titleAndIcon") ? body : nil
            }
        }
    }

    @Test func noButtonInABarHidesItsWordBehindASymbol() throws {
        for file in AppSource.swiftFiles(under: "App/Albumist") {
            let source = try AppSource.read(file)
            guard source.contains(".titleAndIcon") else { continue }
            #expect(Self.hiddenWords(in: source).isEmpty, "\(file): a label in a bar shows only its symbol, use its word")
        }
        let album = AppSource.code(try AppSource.read("App/Albumist/Views/AlbumsView.swift"), keepStrings: true)
        #expect(album.contains("Button(\"Rückgängig\") { undoing = state }"), "the album's page names its undo by its word")
    }

    /// The check finds the button as it was, and lets a label outside a bar and the word alone pass.
    @Test func theCheckFindsTheButtonAsItWas() {
        let before = """
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { go() } label: { Label("Rückgängig", systemImage: "arrow").labelStyle(.titleAndIcon) } } }
        """
        #expect(Self.hiddenWords(in: before).count == 1)
        let after = """
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Rückgängig") { go() } } }
        Label("Rückgängig", systemImage: "arrow").labelStyle(.titleAndIcon)
        """
        #expect(Self.hiddenWords(in: after).isEmpty)
    }
}
