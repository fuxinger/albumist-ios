import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// What only the App's sources and texts can say of the passport (second check, 22.12.2026).
@Suite("The passport in the App's sources")
struct PassportSourceTests {
    /// The big number stands above its word: with it in the word too, the page said „12“ and „12 Länder im Pass“ (M1).
    @Test func theWordUnderTheBigNumberHasNoNumber() throws {
        let words = try AppSource.read("App/Albumist/Views/Passport/PassportWords.swift")
        for word in ["Land im Pass", "Länder im Pass", "Reise im Pass", "Reisen im Pass"] {
            #expect(words.contains("String(localized: \"\(word)\")"), "\(word)")
        }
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
