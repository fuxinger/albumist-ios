import Foundation
import Testing
import AlbumistTestSupport

/// "Bild sichern" in iOS's share sheet adds a picture to the user's photos, and for that Apple requires a purpose text of its own
/// (`NSPhotoLibraryAddUsageDescription`). iOS ends an app without it when the user taps, also one that has the text for reading and
/// writing. Nothing builds or fails without it, so it is checked here (Z493, 23.12.2026: the passport's picture was shared so).
@Suite("Sharing a picture: iOS may save it")
struct PictureSavingSourceTests {
    private static let key = "NSPhotoLibraryAddUsageDescription"

    /// Whether `code` hands iOS's share sheet a picture and lets it offer to save it.
    static func offersToSave(_ code: String) -> Bool {
        let code = code.filter { !$0.isWhitespace }
        let picture = ["png", "jpeg", "heic", "image", "tiff"].contains { code.contains("exportedContentType:.\($0))") }
        let sheet = code.contains("UIActivityViewController(") && !code.contains("excludedActivityTypes=[.saveToCameraRoll")
        return picture || sheet || code.contains("ShareLink(item:Image(")
    }

    @Test("Where the app shares a picture, the text iOS asks with is there in German and English")
    func thePurposeIsSaid() throws {
        let sharing = try AppSource.swiftFiles(under: "App/Albumist").filter { Self.offersToSave(AppSource.code(try AppSource.read($0))) }
        #expect(sharing.contains("App/Albumist/Views/Passport/PassportShareView.swift"), "the rule no longer finds the passport's picture: \(sharing)")

        let lines = try AppSource.read("App/project.yml").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let german = try #require(lines.first { $0.hasPrefix(Self.key + ":") }, "\(sharing) offer \"Bild sichern\" without \(Self.key)")
        #expect(german.hasSuffix(": \"Albumist fügt deinen Fotos nur das Bild hinzu, das du beim Teilen selbst sicherst.\""))
        let catalog = try JSONSerialization.jsonObject(with: Data(AppSource.read("App/Albumist/Resources/InfoPlist.xcstrings").utf8))
        let strings = try #require((catalog as? [String: Any])?["strings"] as? [String: [String: [String: [String: [String: String]]]]])
        #expect(strings[Self.key]?["localizations"]?["en"]?["stringUnit"]?["value"] == "Albumist only adds the picture you choose to save when you share it.")
    }

    @Test("A sheet that leaves saving out needs no text, one that offers it does")
    func whatOffersToSave() {
        #expect(Self.offersToSave("DataRepresentation(exportedContentType: .png) { try await $0.pngData() }"))
        #expect(Self.offersToSave("let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)"))
        #expect(!Self.offersToSave("""
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.excludedActivityTypes = [.saveToCameraRoll]
        """))
        #expect(!Self.offersToSave("ShareLink(item: shareText) { Text(verbatim: name) }"))
    }
}
