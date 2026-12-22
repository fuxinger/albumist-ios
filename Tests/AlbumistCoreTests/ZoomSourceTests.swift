import Foundation
import Testing
import AlbumistTestSupport

/// A photo opens out of the thumbnail that was tapped (F18, Fuchs' iPhone 17.12.2026: opened from the search the photo wobbled).
/// The search kept the tapped thumbnail in a `@State` of its own, which the cover read as it was before the tap: the photo grew
/// out of the middle of the screen, the next one out of the photo opened before it (Mac proof 50985756285, slow motion). What a
/// cover grows out of therefore comes with its item, on every screen.
@Suite("A photo opens out of its thumbnail")
struct ZoomSourceTests {
    @Test func everyCoverTakesItsSourceFromItsItem() throws {
        var checked = 0
        for path in AppSource.swiftFiles(under: "App/Albumist/Views") {
            let code = AppSource.code(try AppSource.read(path)).filter { !$0.isWhitespace }
            let covers = code.components(separatedBy: ".fullScreenCover(item:").dropFirst()
            for cover in covers {
                let content = try #require(Self.firstBraces(in: cover), "\(path): the cover shows nothing")
                guard let zoom = content.range(of: ".navigationTransition(.zoom(sourceID:") else { continue }
                // "startinPhotoViewer(…)": the cover's item under the name it has there.
                let item = try #require(content.range(of: "in").map { String(content[..<$0.lowerBound]) }, "\(path): the cover names no item")
                let source = content[zoom.upperBound...].prefix(while: { $0 != "," })
                #expect(source.hasPrefix(item + "."), "\(path): the photo grows out of '\(source)', not of its item '\(item)'")
                checked += 1
            }
        }
        #expect(checked >= 5, "the search, the photos, the albums, a country's photos and a suggestion's: \(checked)")
    }

    /// What stands between the first brace and the one that closes it.
    private static func firstBraces(in code: String) -> String? {
        guard let start = code.firstIndex(of: "{") else { return nil }
        var depth = 0
        for index in code[start...].indices {
            if code[index] == "{" { depth += 1 }
            if code[index] == "}" { depth -= 1 }
            if depth == 0 { return String(code[code.index(after: start)..<index]) }
        }
        return nil
    }

    /// The search marks each thumbnail with the key its tap hands on.
    @Test func theSearchHandsOnTheTappedThumbnail() throws {
        let code = AppSource.code(try AppSource.read("App/Albumist/Views/SearchView.swift"), keepStrings: true).filter { !$0.isWhitespace }
        #expect(code.contains("open(id,from:key)}label:{") && code.contains(".matchedTransitionSource(id:key,in:zoom)"))
        #expect(code.contains("viewing=PhotoViewer.Start(id:id,ids:ids,reasons:result.reasons,source:key)"))
    }
}
