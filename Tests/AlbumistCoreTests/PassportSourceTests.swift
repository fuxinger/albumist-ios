import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// What only the App's sources and texts can say of the passport (second check, 22.12.2026).
@Suite("The passport in the App's sources")
struct PassportSourceTests {
    /// The big number stands above its word: with it in the word too, the page said „12“ and „12 Länder im Pass“ (M1).
    @Test func theWordUnderTheBigNumberHasNoNumber() throws {
        let catalog = try StringCatalogTests.catalog()
        for key in ["%lld Länder im Pass", "%lld Reisen im Pass"] {
            let entry = try #require(catalog[key], "\(key)")
            let texts = CatalogWordingTests.german(key, entry) + CatalogWordingTests.english(entry)
            #expect(texts.count >= 4, "one and other in both languages: \(texts)")
            for text in texts { #expect(!text.contains("%"), "\(key): \(text)") }
        }
    }

    /// Waiting in a loop for a task somebody else has to clear away freezes the main thread for good (S1): `OneLoading` is the one place
    /// that may.
    @Test func nobodyWaitsInALoopForATask() throws {
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            let code = AppSource.code(try AppSource.read(path))
            #expect(code.range(of: #"while\b[^\n{]*\{[^\n}]*await[^\n}]*\.value\b"#, options: .regularExpression) == nil, "\(path)")
        }
        let geography = try AppSource.read("App/Albumist/Views/Passport/PassportGeography.swift")
        #expect(geography.contains("OneLoading()"))
    }
}
