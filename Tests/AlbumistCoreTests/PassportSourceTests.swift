import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// What only the App's sources and texts can say of the passport (second check, 22.12.2026).
@Suite("The passport in the App's sources")
struct PassportSourceTests {
    /// The big number stands above its word: with it in the word too, the page said „12“ and „12 Länder im Pass“ (M1). One word on one
    /// line, or the lines under it move down onto the fields of the page (Mac run 51079186577).
    @Test func theWordUnderTheBigNumberHasNoNumber() throws {
        let words = try AppSource.read("App/Albumist/Views/Passport/PassportWords.swift")
        for word in ["Land", "Länder", "Reise", "Reisen"] {
            #expect(words.contains("String(localized: \"\(word)\")"), "\(word)")
        }
        let page = AppSource.code(try AppSource.read("App/Albumist/Views/Passport/PassportOverviewPage.swift"))
        #expect(page.contains("PassportWords.unit(number, trips: onlyTrips)).font(PassportStyle.serif(23)).lineLimit(1)"))
    }

    /// Beside „‹ Übersicht“ the bar has no room for „Reisepass“ (it said „Reisepa…“), and one arrow says that a tile opens (the second one
    /// stood alone under the numbers; Mac run 51079186577).
    @Test func theBarAndTheTilesSayThingsOnce() throws {
        let view = AppSource.code(try AppSource.read("App/Albumist/Views/Passport/PassportView.swift"), keepStrings: true)
        #expect(view.contains("return trail.last == nil ? Text(\"Reisepass\") : Text(verbatim: \"\")"))
        #expect(view.contains("if !isDown { Text(verbatim: PassportWords.title(last.page)).lineLimit(1) }"))
        let tiles = try AppSource.read("App/Albumist/Views/Start/StartWorldTile.swift")
        let tile = try #require(AppSource.body(of: "private struct WorldTile<Picture: View>: View", in: tiles))
        #expect(tile.components(separatedBy: "chevron.right").count == 2)
        // A trip's line has its photos already ("3 Tage · 14 Fotos · 14 Fotos", Mac run 51091231789).
        let row = try #require(AppSource.body(of: "struct PassportTripRow: View", in: try AppSource.read("App/Albumist/Views/Passport/PassportTrips.swift")))
        #expect(!row.contains("Fotos"))
    }

    /// "Platz für dein nächst…": the page reads as one element, so the screen images see no cut text there (Mac run 51091231789).
    @Test func theFreePageShowsItsHeadlineWhole() throws {
        let pages = try AppSource.read("App/Albumist/Views/Passport/PassportPageView.swift")
        let page = try #require(AppSource.body(of: "private struct PassportNextPage: View", in: pages))
        #expect(page.contains(".fixedSize(horizontal: false, vertical: true)"))
    }

    /// Xcode stops the build at a plural that leaves its number out ("Plural variation requires referencing the number in the string",
    /// Mac run 51038132636); on Linux nothing else reads the catalog that way. For one alone it may ("Entfernt das neue Album"), and in a
    /// substitution.
    @Test func everyPluralNamesItsNumber() throws {
        for (key, entry) in try StringCatalogTests.catalog() {
            for language in ["de", "en"] {
                let localization = StringCatalogTests.localization(entry, language)
                let plural = (localization?["variations"] as? [String: Any])?["plural"] as? [String: Any] ?? [:]
                for text in CatalogWordingTests.texts(plural["other"]) { #expect(text.contains("%"), "\(key), \(language): \(text)") }
            }
        }
    }

    /// Waiting in a loop for a task somebody else has to clear away freezes the main thread for good (S1). These may: `OneLoading`, whose
    /// task clears itself away, and two loops that take the task away before they wait for it.
    static let mayWait: Set<String> = ["Sources/AlbumistCore/Concurrency/OneLoading.swift", "Sources/AlbumistEngine/AnalysisPipeline.swift",
                                       "App/Albumist/Views/PhotoViewer/LivePhotoPlayer.swift"]

    @Test func nobodyWaitsInALoopForATask() throws {
        let paths = AppSource.swiftFiles(under: "App/Albumist") + AppSource.swiftFiles(under: "Sources")
        for path in paths where !Self.mayWait.contains(path) {
            let code = AppSource.code(try AppSource.read(path))
            #expect(code.range(of: #"while\b[^\n{]*\{[^}]*await[^\n}]*\.value\b"#, options: .regularExpression) == nil, "\(path)")
        }
        let geography = try AppSource.read("App/Albumist/Views/Passport/PassportGeography.swift")
        #expect(geography.contains("OneLoading()"))
    }
}
