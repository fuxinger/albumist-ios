import Foundation
import Testing
import AlbumistTestSupport

/// "Deine Foto-Geschichte" left 1.0 (Fuchs 16.12.2026, E30-70; Z240: "diese Geschichte ist komplett
/// schlecht"): the atlas no longer offers it, Apple's on-device model no longer writes it, and nothing
/// shares it as text. The model stays for album titles and for search in sentences. In 1.1 only with
/// a new draft (task list, "Später / 1.1"). The App does not build on Linux, so this reads its code
/// (`AppSource`); comments do not count.
@Suite("Photo story left 1.0")
struct PhotoStoryLeftTests {
    @Test func theAtlasNoLongerTellsAStory() throws {
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            let code = AppSource.code(try AppSource.read(path), keepStrings: true)
            for word in ["Foto-Geschichte", "travelStory(", "Erzähl meine Geschichte", "Text teilen"] {
                #expect(!code.contains(word), "\(path): \(word)")
            }
            // The facts for the model; the map's photo story of a trip (`WorldPhotoStory`) stays.
            #expect(!code.contains(/\bPhotoStory\./), "\(path): PhotoStory")
        }
        let assistant = AppSource.code(try AppSource.read("App/Albumist/Platform/SmartAssistant.swift"), keepStrings: true)
        #expect(assistant.contains("static func tripTitle(") && assistant.contains("static func searchKeywords("),
                "the model's other help went too")
    }
}
