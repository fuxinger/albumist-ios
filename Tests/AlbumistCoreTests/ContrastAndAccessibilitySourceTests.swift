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

    // MARK: D-64 Filled buttons

    /// A system filled button (`.borderedProminent`, `.glassProminent`) fills with the app's teal and draws its words white:
    /// 2.1:1 in dark mode (A144, D-64), where the big buttons are white themselves since E30-148. So each one either has
    /// `Theme.fill` (`.tint(Theme.fill)`) with its words in `Theme.onFill` (`onFillLabel()`), as `PrimaryButtonStyle`, or a
    /// fill of its own with words in a colour of their own (the film's warm white with black words). Code written on its own
    /// text: from the button (`Button`, `ShareLink`, `Link`) the style belongs to, to the end of its modifiers.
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
            let ownWords = button.contains(".onFillLabel()") && button.contains(".tint(Theme.fill)")
            let ownFill = button.contains(".tint(") && !button.contains(".tint(Theme.fill)") && button.contains(".foregroundStyle(")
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
            Label(title, systemImage: systemImage).font(.headline).onFillLabel()
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.fill)
        Button(action: onClose) { Text("Fertig").foregroundStyle(.black) }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            .tint(FilmStyle.warmWhite)
        """
        #expect(Self.filledButtonsWithoutTheirWords(in: after).isEmpty)
        // Dark words on the teal, or white ones on white: one without the other.
        #expect(Self.filledButtonsWithoutTheirWords(in: after.replacingOccurrences(of: ".tint(Theme.fill)", with: "")) == [4])
        #expect(Self.filledButtonsWithoutTheirWords(in: after.replacingOccurrences(of: ".onFillLabel()", with: "")) == [4])
    }

    /// Every filled system button of the App writes on its fill in a colour that holds: `Theme.onFill` on `Theme.fill`
    /// ("Fotos ansehen", "Reise abspielen", "Alle Fotos ansehen" on the map, "Teilen" of the atlas, "Neu aufbauen",
    /// "Weiter" and "Einstellungen öffnen" without photo access, the demo library's button), or its own on its own fill.
    @Test func everyFilledSystemButtonWritesInAColourThatHolds() throws {
        var found = 0
        for file in Self.appFiles {
            let code = try Self.code(file)
            found += code.matches(of: /\.buttonStyle\(\s*\.borderedProminent\s*\)/).count
            let offenders = Self.filledButtonsWithoutTheirWords(in: code)
            #expect(offenders.isEmpty, "\(file), lines \(offenders): no words of their own; .onFillLabel() with .tint(Theme.fill)")
        }
        #expect(found >= 8, "the filled buttons are not found: \(found)")
    }

    /// `onFillLabel()` is `Theme.onFill` while the button can be tapped, and the system's own grey words when not.
    @Test func onFillWordsAreThePrimaryButtonsWords() throws {
        let theme = try Self.code("App/Albumist/DesignSystem/Theme.swift")
        let modifier = try Self.body(["struct OnFillLabel", "func body("], in: theme)
        #expect(modifier.contains(/if\s+isEnabled\s*\{\s*content\.foregroundStyle\(Theme\.onFill\)\s*\}\s*else\s*\{\s*content\s*\}/),
                "\(modifier)")
        let primary = try Self.body(["private struct PrimaryButtonBody", "var body: some View"], in: theme)
        #expect(primary.contains(".foregroundStyle(isEnabled ? Theme.onFill :"), "\(primary)")
        #expect(primary.contains(".background(isEnabled ? Theme.fill :"), "\(primary)")
    }

    /// The big buttons and the chosen filter are white in dark mode (E30-148, Fuchs 24.12.2026: „Muss das unbedingt so Türkises
    /// sein?“), the accent in light mode; what is written on them reads 4.5:1 and more in each.
    @Test func theBigButtonsAreWhiteInDarkMode() throws {
        let theme = try Self.code("App/Albumist/DesignSystem/Theme.swift")
        let fill = try #require(theme.firstMatch(of: /static let fill = Color\(uiColor: UIColor \{ traits in([\s\S]*?)\n    \}\)/)).output.1
        #expect(fill.contains("guard traits.userInterfaceStyle == .dark else { return (UIColor(named:"), "\(fill)")
        let night = try #require(fill.firstMatch(of: /\.high \? \.white : UIColor\(red: ([\d.]+), green: ([\d.]+), blue: ([\d.]+)/))
        let white = SRGB(red: Double(night.output.1)!, green: Double(night.output.2)!, blue: Double(night.output.3)!)
        #expect(Contrast.ratio(white, ThemeColors.groundDark) > 15 && min(white.red, white.green, white.blue) > 0.9, "\(white)")
        let words = try #require(theme.firstMatch(of: /static let onFill = Color\(uiColor: UIColor \{ traits in([\s\S]*?)\n    \}\)/)).output.1
        #expect(words.contains("else { return .white }") && words.contains(".high ? .black : UIColor(ThemeColors.groundDark)"), "\(words)")
        #expect(Contrast.ratio(SRGB(red: 1, green: 1, blue: 1), ThemeColors.accentLight) >= 4.5)
        for (file, chosen) in [("App/Albumist/Views/LibraryView.swift", "b == bucket"), ("App/Albumist/Map/Earth/EarthTripSheet.swift", "isOn")] {
            let code = try Self.code(file)
            #expect(code.contains(".background(\(chosen) ? Theme.fill :") && code.contains(".foregroundStyle(\(chosen) ? Theme.onFill :"), "\(file)")
        }
        // The buttons on cards: the same colour on a wash of itself, 11 % by day and 14 % at night.
        let card = try Self.code("App/Albumist/DesignSystem/CardActionButtonStyle.swift")
        #expect(!card.contains("Theme.accent") && card.contains("isEnabled ? Theme.fill : Theme.noteText") && card.contains("? 0.14 : 0.11"))
        for (words, share, ground) in [(white, 0.14, ThemeColors.cardDark), (white, 0.14, ThemeColors.sheetCardDark),
                                       (ThemeColors.accentLight, 0.11, SRGB(red: 1, green: 1, blue: 1))] {
            #expect(Contrast.ratio(words, Contrast.over(words, opacity: share, on: ground)) >= 4.5, "\(ground)")
        }
    }

    /// Every list and form stands on the app's own ground (`onPageGround()`): the system's is black in dark mode (E30-148).
    @Test func everyListStandsOnThePagesGround() throws {
        var found = 0
        for file in Self.appFiles {
            let lines = try Self.code(file).split(separator: "\n", omittingEmptySubsequences: false)
            for (index, line) in lines.enumerated() {
                guard let opened = line.firstMatch(of: /^(\s*)(return )?(List|Form)\s*[{(]/) else { continue }
                found += 1
                let end = lines[index...].firstIndex { $0 == "\(opened.output.1)}" }
                let next = end.flatMap { lines.indices.contains($0 + 1) ? lines[$0 + 1] : nil } ?? ""
                #expect(next.trimmingCharacters(in: .whitespaces) == ".onPageGround()", "\(file), line \(index + 1): \(next)")
            }
        }
        #expect(found >= 20, "\(found)")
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

    /// "Neueste Reise" is no badge any more but a part of the small line over the place (E30-137): no ground of its own that
    /// its letters could leave (D-22: "D" black on the dark card, 1.3:1), one line that is written smaller where it does not fit; the
    /// stage's shade is worked out for it from the photo (`TravelStageShade`, A204). At the accessibility sizes it stands under the
    /// photo on the page's own ground.
    @Test func theBigTripsNewestHasNoGroundOfItsOwn() throws {
        let hero = try Self.code("App/Albumist/Views/Start/Stage/TravelStageView.swift")
        let words = try Self.body(["struct TravelStageWords", "var body: some View"], in: hero)
        #expect(!words.contains(".background(") && !words.contains("Color.black"), "\(words)")
        #expect(words.contains(".lineLimit(1)") && words.contains(".minimumScaleFactor(0.7)"), "\(words)")
        let large = try Self.body(["struct TravelStageLargeWords", "var body: some View"],
                                  in: Self.code("App/Albumist/Views/Start/Stage/TravelStageLargeWords.swift"))
        #expect(large.contains(".foregroundStyle(.noteText)") && !large.contains("Color.white") && !large.contains(".overlay"), "\(large)")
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
