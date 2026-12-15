import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistEngine
import AlbumistTestSupport
@testable import Albumist

/// The main screens as image tests (rebuild stage S5, 29.11.2026): what the accessibility walk on
/// the small iPhone looked at (`AccessibilityUITests` test1-5, 25-45 Mac minutes and the main
/// source of false reds, finding A28), drawn here in the test host in seconds, in light and dark,
/// at the largest text size, in English, on the small (375 pt) and the largest iPhone (440 pt)
/// and with Increase Contrast (`ScreenVariant.all`), the same seven for every screen.
///
/// Each screen is drawn twice: at the device's size for its picture (`PREVIEW_JPEG screen-…` in
/// the CI log, for the owner to look at once; no pixel comparison yet), and as one tall page for
/// the checks, so nothing needs scrolling and no screen is checked at a scrolled position. The
/// checks read the accessibility elements back, as VoiceOver and the UI walk did, and fail on
/// (`ScreenChecks`, its rules proven on Linux in `ScreenChecksTests`):
/// - a button or link without a label, or labelled "-" or with an SF Symbol name
/// - a format placeholder ("%lld", "%@"); in English a German interface word
/// - text running off the side of the screen (outside a shelf that scrolls sideways)
/// - text cut on one line (its frame one line high and narrower than the text needs)
/// - the folder label of the settings cut (P3-17), a country row of the atlas at the largest size
///   taller than its words need (P3-11), the mosaic's "+N" cut (P3-18), "Animation überspringen"
///   out of reach during the sorting show (P3-18)
/// Apple's own audit (contrast, hit regions, clipped text, descriptions) stays one short UI test:
/// `AccessibilityUITests.test6_MainScreensAuditedOnce`.
///
/// The screens: welcome and access, start, suggestions, a suggestion, atlas, its share picture and
/// a country, the library and the photo viewer, albums, history, settings, search empty and typed
/// (chips, hits, "nicht erkannt"), the preview of a plan, its sorting show, its result and its
/// receipt (the plan carried out on a library in memory), and the sheets "Anpassen" (I-03) and
/// "Sortiert" (I-02) that Fuchs' iPhone found too long or unclear (second check of A101, K13:
/// `ScreenImageTests+Sheets.swift`). Each must show something of its own (`Screen.expected`) and
/// fit the tall page (`RenderedScreen.overflow`), or it fails.
///
/// Language: `Text` takes its words from the view's locale, `String(localized:)` from the run's
/// language (the test host's). So each run draws only the variants of its own language
/// (`ScreenVariant.forThisRun`): CI's app tests the English ones, a second pass with
/// `-testLanguage de` the German ones (step "Screen images in German"). `theRunDrawsInItsOwnLanguage`
/// fails a pass that came up in the wrong language, and every German screen fails on an English
/// interface word, every English one on a German word.
@Suite("Screen images", .serialized)
@MainActor
struct ScreenImageTests {
    enum Screen: String, CaseIterable {
        case onboarding, onboardingAccess, start, restoreNotYet, suggestions, suggestion, atlas, atlasShare, country, library, photoViewer,
             albums, history, settings, search, searchResults, plan, sortingShow, result, receipt, adjust, sorted

        /// What only this screen's own content shows (an identifier "x.y", identifiers starting
        /// "x.", or words of a label): a screen that did not draw fails, even though the tab bar
        /// around it always reads back (second review of S5, round 1).
        var expected: [String] {
            let trips = ScreenFixture.trips.map(\.title)
            switch self {
            case .onboarding: return ["onboarding.letsGo"]
            case .onboardingAccess: return ["access.continue", "access.settings", "onboarding.start"]
            case .start: return trips + ["analysis.summary", "overview.sorted", "overview.suggestionsReady"]
            case .restoreNotYet: return ["overview.restoredFromBackup.retry"]
            case .suggestions, .suggestion: return trips
            case .atlas: return ["atlas.country"]
            case .atlasShare: return ["Vorschau des Teilen-Bilds", "Preview of the share image"]
            case .country: return ["2024"] // a year heading of its photos: the title alone shows on an empty page
            case .library: return ["library.photo"]
            case .photoViewer: return ["viewer.close"]
            case .albums: return ["album.", "albums.", "Albumist"]
            case .history: return ["history.row"]
            case .settings: return ["settings.rootFolder.label"]
            case .search: return ["search.suggestion", "search.example"]
            case .searchResults: return ["search.result", "search.count"]
            case .plan: return ["plan.apply", "plan.bar", "unlock.open"]
            case .sortingShow: return ["show.skip"]
            case .result: return ["result.receipt"]
            case .receipt: return ["receipt.undo", trips[0], trips[1]]
            case .adjust: return ["adjust.newAlbum", "adjust.otherAlbum"]
            case .sorted: return ["sorted.settings", "learnMore.open"]
            }
        }
    }

    /// The typed search of `searchResults`: a place and a year the fixture has, and a word the
    /// search cannot place, so the chips show one "nicht erkannt".
    static let typedSearch = "Roma 2024 qwzx"

    /// Tall enough for the longest page at the largest text size (the settings: about 10,800 pt
    /// in Mac proof 7, 12,230 pt in German at XXXL since A102's places settings, run 46956724676
    /// on 2.12.2026); a page that does not fit fails (`RenderedScreen.overflow`), as it would be
    /// checked only in part.
    static let pageHeight: CGFloat = 14_000

    /// Every main screen in one variant: its picture, and the checks on the whole page.
    @Test(arguments: ScreenVariant.forThisRun)
    func mainScreens(_ variant: ScreenVariant) async throws {
        let outlines = await AtlasOutlines.shared.load(from: nil)
        let fonts = ScreenRendering.lineFonts(variant)
        // The bars pinned to the bottom stop growing at the first accessibility size (`pinnedBar()`).
        let pinnedFonts = ScreenRendering.lineFonts(variant, upTo: .accessibilityMedium)
        for screen in Screen.allCases {
            let model = ScreenFixture.model()
            let plans = try await ScreenFixture.plans(model)
            await Self.searchOnce(before: screen, model)
            let shown = try await ScreenRendering.render(Self.view(screen, model: model, outlines: outlines, plans: plans), variant, model: model,
                                                         expecting: screen.expected)
            ScreenRendering.emit("screen-\(screen.rawValue)-\(variant.name)", shown)
            if screen == .sortingShow { checkSkipInReach(shown) }
            shown.close()

            let page = try await ScreenRendering.render(Self.view(screen, model: model, outlines: outlines, plans: plans), variant,
                                                        height: Self.pageHeight, model: model, expecting: screen.expected)
            defer { page.close() }
            let elements = page.elements()
            print("SCREEN_TREE \(screen.rawValue) \(variant.name): \(elements.count) elements")
            // A screen that did not draw its own content passes unchecked: that is no pass.
            let shows = ScreenTree.shows(elements, screen.expected)
            if !shows {
                // What it did read, so the cause is in the log (Mac proof, no result bundle).
                print("SCREEN_DUMP \(screen.rawValue) \(variant.name): \(elements.prefix(40).map { "\($0.kind.rawValue) '\($0.label)' #\($0.identifier)" })")
            }
            #expect(shows, "\(screen.rawValue) \(variant.name): none of \(screen.expected) read back, the screen did not draw")
            let overflow = page.overflow()
            if overflow > 1 {
                let past = "\(Int(overflow)) pt past \(Int(Self.pageHeight))"
                print("SCREEN_OVERFLOW \(screen.rawValue) \(variant.name): \(past)")
            }
            #expect(overflow <= 1, "\(screen.rawValue) \(variant.name): the page runs \(Int(overflow)) pt past \(Int(Self.pageHeight)), checked only in part")
            let findings = ScreenChecks.findings(in: elements, screen: page.bounds, english: variant.english,
                                                 shelves: page.shelves(), bars: page.bars(), fonts: fonts, pinnedFonts: pinnedFonts)
            for finding in findings {
                print("SCREEN_FAIL \(screen.rawValue) \(variant.name) | \(finding)")
                Issue.record("\(screen.rawValue) \(variant.name): \(finding)")
            }
            if findings.isEmpty { print("SCREEN_OK \(screen.rawValue) \(variant.name)") }
            switch screen {
            case .settings: checkFolderLabel(elements, variant)
            case .searchResults:
                #expect(elements.contains { $0.label.contains("nicht erkannt") || $0.label.contains("not recognized") },
                        "search \(variant.name): no chip says \"nicht erkannt\" for 'qwzx'")
            case .atlas where variant.largest: checkAtlasRows(elements, variant)
            default: break
            }
        }
    }

    // MARK: The known single-line labels and rows

    /// "Ordner für neue Alben" in full, not "Ordner für neue Al…" (P3-17), at every size: as wide
    /// as it needs on one line, or wrapped (`checkFullyShown` of the UI walk).
    func checkFolderLabel(_ elements: [ScreenChecks.Element], _ variant: ScreenVariant) {
        let names = ["Ordner für neue Alben", "Folder for New Albums"]
        guard let label = elements.first(where: { $0.identifier == "settings.rootFolder.label" || names.contains($0.label) }) else {
            Issue.record("settings \(variant.name): the folder label was not found")
            return
        }
        let font = UIFont.preferredFont(forTextStyle: .body, compatibleWith: UITraitCollection(preferredContentSizeCategory: variant.sizeCategory))
        let needed = Double((label.label as NSString).size(withAttributes: [.font: font]).width)
        let frame = label.frame
        let full = ScreenChecks.labelShownInFull(width: Double(frame.width), height: Double(frame.height), needed: needed,
                                                 lineHeight: Double(font.lineHeight))
        print("SCREEN_FACT settings \(variant.name): folder label \(Int(frame.width))x\(Int(frame.height)), needs \(Int(needed)) on one line")
        #expect(full, "settings \(variant.name): the label '\(label.label)' is cut: \(Int(frame.width)) pt wide, needs \(Int(needed))")
    }

    /// At the largest size a country row holds its name in whole words and the year on one line
    /// (P3-11 / G3-01, `checkAtlasRows` of the UI walk).
    func checkAtlasRows(_ elements: [ScreenChecks.Element], _ variant: ScreenVariant) {
        let traits = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        let body = Double(UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits).lineHeight)
        let flag = Double(UIFont.preferredFont(forTextStyle: .title2, compatibleWith: traits).lineHeight)
        let rows = elements.filter { $0.identifier == "atlas.country" }
        #expect(!rows.isEmpty, "atlas \(variant.name): no country row (atlas.country) read back")
        for row in rows {
            let allowed = ScreenChecks.atlasRowAllowedHeight(label: row.label, bodyLine: body, flagLine: flag)
            #expect(Double(row.frame.height) <= allowed,
                    "atlas \(variant.name): the row '\(row.label)' is \(Int(row.frame.height)) pt tall, more than \(Int(allowed)): broken mid-word")
        }
        print("SCREEN_FACT atlas \(variant.name): \(rows.count) country rows measured")
    }

    /// "Animation überspringen" on screen without scrolling, below the navigation bar and above
    /// the tab bar (P3-18, `expectSkipInReach` of the UI walk), at the device's size.
    func checkSkipInReach(_ shown: RenderedScreen) {
        let elements = shown.elements()
        guard let skip = elements.first(where: { $0.identifier == "show.skip" }) else {
            Issue.record("sorting show \(shown.variant.name): no \"Animation überspringen\" (show.skip) read back")
            return
        }
        let reach = ScreenChecks.inReach(skip.frame, screen: shown.bounds, topBar: shown.navigationBar(), bottomBar: shown.tabBar())
        print("SCREEN_FACT sorting show \(shown.variant.name): skip button \(skip.frame), tab bar \(String(describing: shown.tabBar()))")
        #expect(reach, "sorting show \(shown.variant.name): \"Animation überspringen\" out of reach at \(skip.frame)")
    }

    /// The mosaic's "+N" in full at the largest size, not "+…" (P3-18), a quarter of the small
    /// iPhone's width: its width holds the count at half the size its line shows
    /// (`reportMoreCount` of the UI walk, which could not see the count inside its button).
    @Test func theMosaicsCountIsShownInFullAtTheLargestSize() async throws {
        let variant = try #require(ScreenVariant.forThisRun.first { $0.largest })
        let ids = (0..<12).map { AssetID("screen-fixture-mosaic-\($0)") }
        let model = ScreenFixture.model()
        let shown = try await ScreenRendering.render(ThumbnailGrid(ids: ids, total: 36).padding(Theme.Spacing.l), variant, model: model)
        defer { shown.close() }
        ScreenRendering.emit("screen-mosaic-\(variant.name)", shown)
        let count = try #require(shown.elements().first { $0.identifier == "thumbnails.more" || $0.label.hasPrefix("+") },
                                 "no \"+N\" (thumbnails.more) read back")
        let unit = UIFont.systemFont(ofSize: 100, weight: .semibold)
        let size = count.frame.height / unit.lineHeight * 100
        let needed = (count.label as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size * 0.5, weight: .semibold)]).width
        print("SCREEN_FACT mosaic count '\(count.label)' \(count.frame), needs \(Int(needed)) at \(Int(size * 0.5)) pt")
        #expect(ScreenChecks.countShownInFull(width: Double(count.frame.width), neededAtHalfSize: Double(needed)),
                "the mosaic's '\(count.label)' is cut: \(Int(count.frame.width)) pt for \(Int(needed))")
    }

    // MARK: The checks catch broken views

    /// Proof on the Mac that the checks see what they are for, in the same drawing and tree
    /// reading as the screens: each broken view below fails its rule, the fine one passes, and
    /// the run really draws its language (otherwise every language check would pass for the
    /// wrong reason). In the English run the German word fails, in the German run the English one.
    @Test func theChecksCatchBrokenViews() async throws {
        let variant = try #require(ScreenVariant.forThisRun.first)
        let english = variant.english
        let foreign = english ? "Alle Fotos" : "See all photos"
        let fine = english ? "See photos" : "Fotos ansehen"
        let folder = english ? "Folder for New Albums" : "Ordner für neue Alben"
        let wide = english ? "A line that runs far off the side of the screen and on" : "Eine Zeile, die weit über den Rand des Bildschirms hinaus läuft"
        let broken = VStack(alignment: .leading, spacing: 16) {
            Button {} label: { Color.red.frame(width: 44, height: 44) }
            Button {} label: { Image(systemName: "gearshape") }.accessibilityLabel(Text(verbatim: "chevron.right"))
            Text(verbatim: english ? "%lld photos" : "%lld Fotos")
            Text(verbatim: foreign)
            // In a narrow frame of its own: the whole width of the fixed text would widen the stack,
            // and SwiftUI centres the wider stack, every other view 23 pt off the left edge (Mac
            // proof run 46343623710: all of them "off the side", the cut folder name too).
            Text(verbatim: wide).fixedSize().frame(width: 60, alignment: .leading).offset(x: 260)
            Text(verbatim: folder).font(.body).lineLimit(1).frame(width: 90, alignment: .leading)
            Text(verbatim: fine)
            Text("Vorschläge")
            Text(verbatim: String(localized: "Einstellungen"))
        }
        .padding(Theme.Spacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        let shown = try await ScreenRendering.render(broken, variant, model: AppModel())
        defer { shown.close() }
        let elements = shown.elements()
        print("SCREEN_TREE broken views \(variant.name): \(elements.map { "\($0.kind.rawValue) '\($0.label)' \($0.frame)" })")
        let found = ScreenChecks.findings(in: elements, screen: shown.bounds, english: english, shelves: shown.shelves(),
                                          bars: shown.bars(), fonts: ScreenRendering.lineFonts(variant))
        print("SCREEN_PROOF \(variant.name) \(found.map(\.description))")
        func problems(of label: String) -> Set<ScreenChecks.Problem> { Set(found.filter { $0.label == label }.map(\.problem)) }
        #expect(found.contains { $0.problem == .noLabel }, "an unlabelled button passed")
        #expect(problems(of: "chevron.right").contains(.symbolName))
        #expect(problems(of: english ? "%lld photos" : "%lld Fotos").contains(.placeholder))
        #expect(problems(of: foreign).contains(english ? .germanWord : .englishWord))
        #expect(problems(of: wide).contains(.offSide))
        #expect(problems(of: folder).contains(.cutOnOneLine))
        #expect(problems(of: fine).isEmpty)
        // Both ways a text gets its words: `Text` from the view's locale, `String(localized:)` from the run.
        let words = english ? ["Suggestions", "Settings"] : ["Vorschläge", "Einstellungen"]
        for word in words {
            #expect(elements.contains { $0.label == word }, "\(variant.name) did not draw '\(word)': a picture in the wrong language")
        }
    }

    /// The run draws in the language it was started in: CI's app tests in English, the second
    /// pass in German (`ALBUMIST_SCREEN_LANGUAGE`, `-testLanguage de`). A German pass that came up
    /// in English fails here instead of drawing nothing German.
    @Test func theRunDrawsInItsOwnLanguage() {
        let language = ScreenVariant.runLanguage
        let asked = ProcessInfo.processInfo.environment["ALBUMIST_SCREEN_LANGUAGE"]
        print("SCREEN_LANGUAGE \(language) (asked: \(asked ?? "-")): \(ScreenVariant.forThisRun.map(\.name).joined(separator: " "))")
        if let asked { #expect(language == asked, "the screen images were asked for in '\(asked)' and run in '\(language)'") }
        #expect(String(localized: "Einstellungen") == (language == "en" ? "Settings" : "Einstellungen"))
        #expect(!ScreenVariant.forThisRun.isEmpty)
    }
}

/// The screens' views (`view`), out of the suite's body so it stays readable.
@MainActor
extension ScreenImageTests {
    /// The screen's view, in the app's tabs where the app shows it in them.
    static func view(_ screen: Screen, model: AppModel, outlines: [AtlasOutlines.Country], plans: ScreenFixture.Plans) throws -> AnyView {
        switch screen {
        case .onboarding, .onboardingAccess, .start, .restoreNotYet, .suggestions, .suggestion, .atlas, .atlasShare, .country:
            return try browsingView(screen, model: model, outlines: outlines)
        case .library, .photoViewer, .albums, .history, .settings, .search, .searchResults:
            return libraryView(screen, model: model, plans: plans)
        case .plan, .result, .receipt, .sortingShow:
            return planView(screen, model: model, plans: plans)
        case .adjust, .sorted:
            return try sheetView(screen, model: model)
        }
    }

    /// The first run, the start tab with its suggestions, and the atlas.
    private static func browsingView(_ screen: Screen, model: AppModel, outlines: [AtlasOutlines.Country]) throws -> AnyView {
        switch screen {
        case .onboarding:
            return AnyView(OnboardingView())
        case .onboardingAccess:
            return AnyView(OnboardingView(path: [.access]))
        case .start, .restoreNotYet:
            if screen == .restoreNotYet { model.restoredFromBackup = ScreenFixture.restoreNotYet }
            return AnyView(ScreenTabs(selected: 0) { OverviewView() })
        case .suggestions:
            return AnyView(ScreenTabs(selected: 0) { ProposalListView(area: nil) })
        case .suggestion:
            let proposal = try #require(model.proposals.first, "the fixture has no suggestion")
            return AnyView(ScreenTabs(selected: 0) { ProposalDetailView(proposal: proposal) })
        case .atlas:
            let atlas = AtlasRenderingTests.sampleAtlas()
            return AnyView(ScreenTabs(selected: 0) {
                ScrollView {
                    AtlasContent(atlas: atlas, outlines: outlines, revealed: atlas.countryCodes.count)
                        .padding(Theme.Spacing.l)
                }
                .background(Theme.background)
                .navigationTitle("Reise-Atlas")
            })
        case .atlasShare:
            // The sheet "Reise-Atlas teilen" as the atlas opens it (`ShareCardSheet`).
            return AnyView(ShareCardSheet(atlas: AtlasRenderingTests.sampleAtlas(), sortedPhotos: 12_480, map: nil))
        case .country:
            return AnyView(ScreenTabs(selected: 0) { CountryPhotosView(code: "IT", year: nil) })
        default:
            preconditionFailure("\(screen) is not a screen of the start tab")
        }
    }

    /// The library, the albums, the settings and the search.
    private static func libraryView(_ screen: Screen, model: AppModel, plans: ScreenFixture.Plans) -> AnyView {
        switch screen {
        case .library:
            return AnyView(ScreenTabs(selected: 1) { LibraryView() })
        case .photoViewer:
            // As a grid opens it (full screen, its own bar); no photo is in Photos, so it shows
            // what it shows while a photo cannot load.
            let ids = ScreenFixture.photoIDs(trip: 0)
            return AnyView(PhotoViewer(ids: ids, current: ids[0], showsInfo: true))
        case .albums:
            // With the albums the plan made, as after the first run.
            model.inventory = plans.inventory
            return AnyView(ScreenTabs(selected: 2) { AlbumsView() })
        case .history:
            // With the change the plan made, as after the first run.
            model.history = [plans.done]
            return AnyView(ScreenTabs(selected: 2) { HistoryView() })
        case .settings:
            return AnyView(NavigationRoot { SettingsView() })
        case .search:
            let input = SearchInput()
            return AnyView(ScreenTabs(selected: 3, search: input) { SearchView(input: input) })
        case .searchResults:
            let input = SearchInput()
            input.text = typedSearch
            return AnyView(ScreenTabs(selected: 3, search: input) { SearchView(input: input) })
        default:
            preconditionFailure("\(screen) is not a screen of the library, albums or search")
        }
    }

    /// The preview of a plan, its result and receipt, and the show while it runs.
    private static func planView(_ screen: Screen, model: AppModel, plans: ScreenFixture.Plans) -> AnyView {
        switch screen {
        case .plan:
            // The preview of the first two trips, as "Anlegen" on their suggestions opens it.
            return AnyView(ScreenTabs(selected: 0) { PlanReviewView(prebuilt: plans.draft) })
        case .result:
            model.inventory = plans.inventory
            // The result as the preview shows it once the plan ran (`PlanReviewView.resultCard`).
            return AnyView(ScreenTabs(selected: 0) {
                ScrollView {
                    ResultCard(plan: plans.done, screenPadding: Theme.Spacing.l).padding(Theme.Spacing.l)
                }
                .background(Theme.background)
                .navigationTitle("Ergebnis")
                .navigationBarTitleDisplayMode(.inline)
            })
        case .receipt:
            model.inventory = plans.inventory
            return AnyView(ScreenTabs(selected: 2) { PlanReceiptView(plan: plans.done) })
        case .sortingShow:
            // As the preview shows it while its plan runs (`PlanReviewView`).
            let albums = ScreenFixture.showAlbums()
            return AnyView(ScreenTabs(selected: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                        SortingShow(albums: albums, screenPadding: Theme.Spacing.l) {}
                    }
                    .padding(Theme.Spacing.l)
                }
                .background(Theme.background)
                .navigationTitle("Vorschau")
                .navigationBarTitleDisplayMode(.inline)
            })
        default:
            preconditionFailure("\(screen) is not a screen of a plan")
        }
    }
}
