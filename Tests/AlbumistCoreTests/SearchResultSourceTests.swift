import Foundation
import Testing
import AlbumistTestSupport

/// Photo cells as VoiceOver hears them outside the day grids (design wave 3): a search result
/// and an album's photo say the photo's date and time on the clock where it was taken, as the
/// grids (`PhotoGrid.spokenDate`) and the photo view's title do (decision of 19.11.2026,
/// "Ortszeit am Aufnahmeort wie Apple Fotos"). Before, they told the iPhone's clock: a photo
/// taken in Rome at 09:18 was 7:18 on a Mac set to UTC, another time than its own title. One
/// function names them (`AssetThumbnail.spokenDate`). The App does not build on Linux, so the
/// test reads its code (`AppSource`).
@Suite("Search results and album photos on the photo's own clock")
struct SearchResultSourceTests {
    static let thumbnail = "App/Albumist/Views/AssetThumbnail.swift"

    /// A result and an album's photo are named by the photo's clock; without a date "Foto", as
    /// before.
    @Test func aResultSaysThePhotosOwnClock() throws {
        let cells = [("App/Albumist/Views/SearchView.swift", ["struct SearchView", "private func thumbnail("],
                      ".accessibilityLabel(Text(AssetThumbnail.spokenDate(hit?.asset.creationDate, facts: hit)))"),
                     ("App/Albumist/Views/AlbumsView.swift", ["private func tile("],
                      ".accessibilityLabel(Text(AssetThumbnail.spokenDate(model.creationDates[photo], facts: model.factsByID[photo])))")]
        // Then where it was taken, as the thumbnail's value after a video's length, read right after the name (A144, D-67);
        // no value of the cell's own, which hid the length (UI run 49773632670, flow-full).
        let places = ["App/Albumist/Views/SearchView.swift": "AssetThumbnail(id: id, side: Self.photoSide, place: PhotoSpeech.place(of: hit))",
                      "App/Albumist/Views/AlbumsView.swift":
                        "AssetThumbnail(id: photo, side: Self.photoSide, place: PhotoSpeech.place(of: model.factsByID[photo]))"]
        for (path, place, label) in cells {
            let code = AppSource.code(try AppSource.read(path), keepStrings: true)
            let cell = try #require(AppSource.body(of: place, in: code), "\(path): no photo cell")
            #expect(cell.contains(label), "\(path): \(cell)")
            #expect(cell.contains(places[path] ?? "-"), "\(path): no place after the date: \(cell)")
            #expect(!cell.contains(".accessibilityValue("), "\(path): the cell's own value hides a video's length: \(cell)")
            #expect(!code.contains("creationDate?.formatted(") && !code.contains("creationDates[photo]?.formatted("),
                    "\(path): a photo cell tells the iPhone's clock")
        }
        let code = AppSource.code(try AppSource.read(Self.thumbnail), keepStrings: true)
        let spoken = try #require(AppSource.body(of: ["extension AssetThumbnail", "static func spokenDate("], in: code),
                                  "no spokenDate beside the thumbnail")
        for part in ["guard let date else { return String(localized: \"Foto\") }",
                     "InboxDays.clock(of: facts, homeZone: nil, currentZone: .current)",
                     "LocalTime.wallClock(date, in: zone)",
                     "Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: .gmt)"] {
            #expect(spoken.contains(part), "\(part): \(spoken)")
        }
    }

    /// The two country pages still told the iPhone's clock: under "2024" a photo of New Year's morning in Auckland was said to be of
    /// 31 December 2023 (Z392 K5). No view formats a capture date by itself.
    @Test func noViewTellsTheIPhonesClock() throws {
        let files = AppSource.swiftFiles(under: "App/Albumist")
        #expect(files.count > 100)
        for path in files {
            let code = AppSource.code(try AppSource.read(path), keepStrings: true)
            #expect(!code.contains("creationDate?.formatted(") && !code.contains("creationDate.formatted("), "\(path): `AssetThumbnail.spokenDate`")
        }
        for path in ["App/Albumist/Views/CountryPhotosView.swift", "App/Albumist/Views/Passport/PassportCountrySection.swift"] {
            let code = AppSource.code(try AppSource.read(path), keepStrings: true)
            #expect(code.contains(".accessibilityLabel(Text(AssetThumbnail.spokenDate(facts.asset.creationDate, facts: facts)))"), "\(path)")
        }
    }
}
