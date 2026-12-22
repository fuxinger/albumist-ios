import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Design review A144, package B1 "Kontrast und Barrierefreiheit" (16.12.2026; findings D-64, D-22, D-42, D-66, D-67,
/// D-68, D-69, D-37, D-65 of `ZUSAMMENFUEHRUNG.md`). The App does not build on Linux, so most of these tests read its
/// code (`AppSource`); the sorting show's sizes and the share picture's words are core rules and are tested as such.
/// Each rule that scans the whole App is first shown to catch the code it was written against (red) and to pass the
/// fixed code (green), on samples.
@Suite("Design review A144, B1: contrast and accessibility")
struct ContrastAndAccessibilitySourceTests {
    static func code(_ path: String, keepStrings: Bool = false) throws -> String {
        AppSource.code(try AppSource.read(path), keepStrings: keepStrings)
    }

    static func body(_ path: [String], in file: String) throws -> String {
        try #require(AppSource.body(of: path, in: file), "\(path) is not there")
    }

    static var appFiles: [String] { AppSource.swiftFiles(under: "App/Albumist") }

    /// The line at `offset` and every following line that starts with "." (blank lines, left by comments, are passed
    /// over): the modifiers of the view written there.
    static func chain(at offset: String.Index, in text: String) -> String {
        let start = text[..<offset].lastIndex(of: "\n").map { text.index(after: $0) } ?? text.startIndex
        var lines: [Substring] = []
        for (index, line) in text[start...].split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let trimmed = line.drop(while: { $0 == " " })
            if index > 0 && trimmed.isEmpty { continue }
            if index > 0 && !trimmed.hasPrefix(".") { break }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    static func line(of offset: String.Index, in text: String) -> Int {
        text[..<offset].reduce(into: 1) { if $1 == "\n" { $0 += 1 } }
    }

    // MARK: D-64 Filled buttons on the teal

    /// A system filled button (`.borderedProminent`, `.glassProminent`) draws its words white. On the app's teal that
    /// reads 2.1:1 in dark mode (A144, D-64), so each one either writes in `Theme.onAccent` (`onAccentLabel()`, as
    /// `PrimaryButtonStyle` does), or has a fill of its own (`.tint`) with words in a colour of their own (the film's
    /// warm white with black words). Code written on its own text: from the button (`Button`, `ShareLink`, `Link`) the
    /// style belongs to, to the end of its modifiers.
    static func filledButtonsWithoutTheirWords(in code: String) -> [Int] {
        var offenders: [Int] = []
        for match in code.matches(of: /\.buttonStyle\(\s*(\.borderedProminent|BorderedProminentButtonStyle\(\)|\.glassProminent)\s*\)/) {
            let before = code[..<match.range.lowerBound]
            let opened = [before.range(of: "Button", options: .backwards), before.range(of: "ShareLink", options: .backwards),
                          before.range(of: "Link(", options: .backwards)].compactMap { $0?.lowerBound }.max()
            guard let opened else {
                offenders.append(line(of: match.range.lowerBound, in: code))
                continue
            }
            let button = String(code[opened..<match.range.lowerBound]) + chain(at: match.range.lowerBound, in: code)
            let ownWords = button.contains(".onAccentLabel()")
            let ownFill = button.contains(".tint(") && button.contains(".foregroundStyle(")
            if !ownWords && !ownFill { offenders.append(line(of: match.range.lowerBound, in: code)) }
        }
        return offenders
    }

    /// The rule catches the buttons as they were (white on the teal) and passes them as they are now.
    @Test func theFilledButtonRuleCatchesWhiteWordsOnTheTeal() {
        let before = """
        Button(action: action) {
            Label(title, systemImage: systemImage).font(.headline).frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.borderedProminent)
        ShareLink(item: image) {
            Label("Teilen", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        """
        #expect(Self.filledButtonsWithoutTheirWords(in: before) == [4, 8])
        let after = """
        Button(action: action) {
            Label(title, systemImage: systemImage).font(.headline).onAccentLabel()
        }
        .buttonStyle(.borderedProminent)
        Button(action: onClose) { Text("Fertig").foregroundStyle(.black) }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            .tint(FilmStyle.warmWhite)
        """
        #expect(Self.filledButtonsWithoutTheirWords(in: after).isEmpty)
    }

    /// Every filled system button of the App writes on its fill in a colour that holds: `Theme.onAccent` on the teal
    /// ("Fotos ansehen", "Reise abspielen", "Alle Fotos ansehen" on the map, "Teilen" of the atlas, "Neu aufbauen",
    /// "Weiter" and "Einstellungen öffnen" without photo access, the demo library's button), or its own on its own fill.
    @Test func everyFilledSystemButtonWritesInAColourThatHolds() throws {
        var found = 0
        for file in Self.appFiles {
            let code = try Self.code(file)
            found += code.matches(of: /\.buttonStyle\(\s*\.borderedProminent\s*\)/).count
            let offenders = Self.filledButtonsWithoutTheirWords(in: code)
            #expect(offenders.isEmpty, "\(file), lines \(offenders): white words on the teal; write them with .onAccentLabel()")
        }
        #expect(found >= 8, "the filled buttons are not found: \(found)")
    }

    /// `onAccentLabel()` is `Theme.onAccent` while the button can be tapped, and the system's own grey words when not.
    @Test func onAccentWordsAreThePrimaryButtonsWords() throws {
        let theme = try Self.code("App/Albumist/DesignSystem/Theme.swift")
        let modifier = try Self.body(["struct OnAccentLabel", "func body("], in: theme)
        #expect(modifier.contains(/if\s+isEnabled\s*\{\s*content\.foregroundStyle\(Theme\.onAccent\)\s*\}\s*else\s*\{\s*content\s*\}/),
                "\(modifier)")
        let primary = try Self.body(["private struct PrimaryButtonBody", "var body: some View"], in: theme)
        #expect(primary.contains(".foregroundStyle(isEnabled ? Theme.onAccent :"), "\(primary)")
    }

    /// Text on a solid teal of its own (`.background(Theme.accent, …)`, no wash of it) is in `Theme.onAccent`, never
    /// white: the atlas card's "Karte öffnen" read 2.1:1 in dark mode.
    @Test func wordsOnASolidTealAreOnAccent() throws {
        var found = 0
        for file in Self.appFiles {
            let code = try Self.code(file)
            for match in code.matches(of: /\.background\(\s*Theme\.accent\s*[,)]/) {
                found += 1
                let start = code[..<match.range.lowerBound]
                let lines = start.split(separator: "\n", omittingEmptySubsequences: false).suffix(6).joined(separator: "\n")
                #expect(lines.contains("Theme.onAccent"), "\(file), line \(Self.line(of: match.range.lowerBound, in: code)): \(lines)")
                #expect(!lines.contains(/foregroundStyle\(\s*(\.white|Color\.white)\s*\)/),
                        "\(file), line \(Self.line(of: match.range.lowerBound, in: code)): white on the teal")
            }
        }
        #expect(found >= 4, "\(found)")
    }

    // MARK: D-22 The big trip's badge

    /// The badge of the big trip stays inside its ground at every size: a rounded rectangle instead of a capsule,
    /// whose round ends cut the first and last letters of four lines at AX5 ("D" black on the dark card, 1.3:1),
    /// no bigger than AX1 as the cards' badges, black on solid white. At the accessibility sizes, where the name and the
    /// button come first (Entwurf A, E30-100), only VoiceOver hears it, as the photo's value.
    @Test func theBigTripsBadgeStaysInsideItsGround() throws {
        let hero = try Self.code("App/Albumist/Views/Start/TravelHeroCard.swift")
        let badge = try Self.body(["struct TravelHeroCard", "private var newest: some View"], in: hero)
        #expect(!badge.contains("Capsule()"), "\(badge)")
        #expect(badge.contains("in: RoundedRectangle(cornerRadius:"), "\(badge)")
        #expect(badge.contains(".dynamicTypeSize(...DynamicTypeSize.accessibility1)"), "\(badge)")
        #expect(badge.contains(".foregroundStyle(Color.black)") && badge.contains(".background(Color.white,"), "\(badge)")
        #expect(badge.contains(".fixedSize(horizontal: false, vertical: true)"), "\(badge)")
        let large = try Self.body(["struct TravelHeroCard", "private func largestText("], in: hero)
        #expect(!large.contains("newest"), "\(large)")
    }

    // MARK: D-42 The sorting show on the small iPhone

    /// Apple's smallest text, and the label's sizes at the standard text size (subheadline, caption).
    static let smallest = 11.0
    static let labelSizes = [15.0, 12.0]

    /// On the iPhone SE (343 pt for the show, about 313 pt left for the scene) the album's name and count were scaled
    /// with the whole scene, to about 12 and 10 pt, and in the image test's lower screen to 10 and 8 pt (A144, D-42).
    /// Now only the picture is scaled: the labels keep their text size and their room, and the scene still fits.
    @Test func theAlbumsNameAndCountKeepTheirTextSize() {
        let small = SortingShowLayout(width: 343, largeText: false, room: 313)
        // Before: the whole scene scaled, the count below Apple's smallest text.
        #expect(12 * min(1, 313 / small.height) < Self.smallest, "\(small.height)")
        let scale = small.scale(toFit: 313, labels: true)
        #expect(scale < 1 && scale > 0.7, "\(scale)")
        #expect(small.photo * scale > 75, "the photos shrink too far: \(small.photo * scale)")
        for width in [320.0, 343, 375, 408, 488] {
            for largeText in [false, true] {
                let full = SortingShowLayout(width: width, largeText: largeText)
                for room in stride(from: full.height + 40, through: 160, by: -7) {
                    let layout = SortingShowLayout(width: width, largeText: largeText, room: room)
                    let scale = layout.scale(toFit: room, labels: true)
                    let what = "width \(width), large \(largeText), room \(room)"
                    #expect(scale <= 1 && scale >= SortingShowLayout.smallestScale, "\(what): \(scale)")
                    if scale > SortingShowLayout.smallestScale {
                        #expect(layout.shownHeight(scale: scale, labels: true) <= room + 0.5, "\(what)")
                    }
                    if room >= layout.height { #expect(scale == 1, "\(what)") }
                    for size in Self.labelSizes {
                        let onScreen = size * scale * SortingShowLayout.labelScale(scale: scale)
                        #expect(abs(onScreen - size) < 0.001 && onScreen >= Self.smallest, "\(what): \(onScreen)")
                    }
                    // The labels' room on screen is what the layout keeps for them at text size.
                    let labelsShown = layout.shownHeight(scale: scale, labels: true) - layout.pictureHeight * scale
                    #expect(abs(labelsShown - layout.labelRoom) < 0.001, "\(what): \(labelsShown)")
                }
            }
        }
    }

    /// At the accessibility sizes the header names the album and nothing stands under the cover: the whole scene is
    /// scaled, as before.
    @Test func withoutLabelsTheWholeSceneScalesAsBefore() {
        for room in stride(from: 600.0, through: 150, by: -11) {
            let layout = SortingShowLayout(width: 343, largeText: true, room: room)
            let scale = layout.scale(toFit: room, labels: false)
            #expect(scale == min(1, max(SortingShowLayout.smallestScale, room / layout.height)), "\(room)")
            #expect(layout.shownHeight(scale: scale, labels: false) == layout.height * scale, "\(room)")
        }
        #expect(SortingShowLayout(width: 343, largeText: false).scale(toFit: nil, labels: true) == 1)
    }

    /// The App takes the scale and the height from the layout, and draws the name and count back at their text size.
    @Test func theShowDrawsItsLabelsAtTextSize() throws {
        let show = try Self.code("App/Albumist/Views/SortingShow.swift")
        let scale = try Self.body(["struct SortingShow", "var sceneScale: CGFloat"], in: show)
        #expect(scale.contains("guard let free = sceneRoom else { return 1 }"), "\(scale)")
        #expect(scale.contains("stage.scale(toFit: Double(free), labels: !namesAbove)"), "\(scale)")
        let height = try Self.body(["struct SortingShow", "var shownHeight: CGFloat"], in: show)
        #expect(height.contains("stage.shownHeight(scale: Double(sceneScale), labels: !namesAbove)"), "\(height)")
        let scene = try Self.body(["struct SortingShow", "var scene: some View"], in: show)
        #expect(scene.contains(".frame(height: shownHeight)"), "\(scene)")
        let carousel = try Self.body(["struct SortingShow", "var carousel: some View"], in: show)
        #expect(carousel.contains("labelScale: CGFloat(SortingShowLayout.labelScale(scale: Double(sceneScale)))"), "\(carousel)")
        let pieces = try Self.code("App/Albumist/Views/Show/SortingShowPieces.swift")
        let album = try Self.body(["struct ShowAlbumCover", "var body: some View"], in: pieces)
        #expect(album.contains(/label\s*\.scaleEffect\(labelScale, anchor: \.top\)/), "\(album)")
    }

    // MARK: D-66 Smart Invert

    /// The photos of every `Image(uiImage:)` in `code` whose modifiers do not keep their colours: line numbers.
    static func photosInverted(in code: String) -> [Int] {
        code.ranges(of: "Image(uiImage:").compactMap { range in
            chain(at: range.lowerBound, in: code).contains(".accessibilityIgnoresInvertColors()") ? nil
                : line(of: range.lowerBound, in: code)
        }
    }

    @Test func theSmartInvertRuleCatchesAPhotoWithoutIt() {
        let before = """
        Image(uiImage: image).resizable().scaledToFill()
            .transition(.opacity)
        Image(uiImage: cover)
            .resizable()
            .accessibilityIgnoresInvertColors()
        """
        #expect(Self.photosInverted(in: before) == [1])
    }

    /// With Smart Invert iOS turns the screen's colours round, but not of what keeps its own (A144, D-66: no view did,
    /// so photos, covers, the film and the share picture showed as negatives). Every photo the App draws keeps them:
    /// each `Image(uiImage:)` (thumbnails, covers, the photo view, the film, the moments, the share picture), the
    /// video and the Live Photo's motion, the film's round photos and Apple's satellite pictures under the film.
    @Test func everyPhotoKeepsItsColoursWithSmartInvert() throws {
        var found = 0
        for file in Self.appFiles {
            let code = try Self.code(file)
            found += code.ranges(of: "Image(uiImage:").count
            let inverted = Self.photosInverted(in: code)
            #expect(inverted.isEmpty, "\(file), lines \(inverted): a photo turned to its negative with Smart Invert")
        }
        #expect(found >= 20, "\(found)")
        let uikit = [("App/Albumist/Views/PhotoViewer/VideoSurface.swift", ["struct VideoSurface", "func makeUIView("], "view"),
                     ("App/Albumist/Views/PhotoViewer/LivePhotoPlayer.swift", ["func makeUIView("], "view"),
                     ("App/Albumist/Map/World/Film/FilmMarkers.swift", ["final class FilmStopMark", "init()"], "photo"),
                     ("App/Albumist/Map/World/Film/FilmMap.swift", ["final class FilmMap", "init(flight:"], "view")]
        for (file, path, name) in uikit {
            let body = try Self.body(path, in: try Self.code(file))
            #expect(body.contains("\(name).accessibilityIgnoresInvertColors = true"), "\(file)")
        }
    }
}
