import Foundation
import Testing
import AlbumistTestSupport

/// One rule for how tall a sheet opens (design wave 3, DS-12b): a short explanation or a small
/// form opens at half height and can be pulled to the full height; a whole page with its own
/// navigation (the settings, "Zu Album hinzufügen", the trip workshop) opens at full height; at
/// the accessibility text sizes every sheet opens at full height only, as half a screen shows
/// two lines there. The rule lives in one place (`SheetSize`, `DesignSystem/SheetSize.swift`)
/// and every sheet says its size where it opens. The drag indicator is the system's. Every
/// sheet stands on the app's solid ground (`Theme.background`, set in the same place), as on
/// iOS 26's glass its words could fall below 4.5:1 over a photo or the map. The App does not build on Linux, so these tests
/// read its code (`AppSource`).
@Suite("Sheets: one rule for how tall they open (DS-12b)")
struct SheetSizeSourceTests {
    static let rule = "App/Albumist/DesignSystem/SheetSize.swift"
    /// The map's sheets ("Seit wann?" in the home settings, `HomeSinceSheet`; the world map's own
    /// sheet over it, `WorldMapSheet`, which stays up at 42 % like Apple Maps' and lets the map be used above it) belong to the map's
    /// own thread of work and keep their own heights until it takes the rule: left out on
    /// purpose, by name, so every other sheet of their files is read like any other (review S9
    /// of H14; the world map came from main on 27.11.).
    static let mapsOwn: Set<String> = ["HomeSinceSheet", "WorldMapSheet"]

    /// Every Swift file of the App.
    static var files: [String] { AppSource.swiftFiles(under: "App/Albumist") }

    /// The code of `path` (comments blanked, strings kept).
    static func code(_ path: String) throws -> String {
        AppSource.code(try AppSource.read(path), keepStrings: true)
    }

    /// `text` without any white space, so a check does not depend on how a line is broken.
    static func squeezed(_ text: String) -> String {
        String(text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.map(Character.init))
    }

    /// The rule: three sizes, and the heights each allows at a text size, which the modifier reads
    /// from the environment, so a sheet follows the text size even while it is open. The fitted one is as high as its content
    /// says, at half height until then.
    @Test func theRuleIsOnePlaceThatReadsTheTextSize() throws {
        let rule = try Self.code(Self.rule)
        let sizes = Self.squeezed(try #require(AppSource.body(of: ["enum SheetSize"], in: rule)))
        #expect(sizes.hasPrefix("{caseshortcasefittedcasepage"), "\(sizes)")
        let declaration = "func detents(at typeSize: DynamicTypeSize, content: CGFloat = 0) -> Set<PresentationDetent>"
        let detents = Self.squeezed(try #require(AppSource.body(of: ["enum SheetSize", declaration], in: rule)))
        #expect(detents == "{ifself==.page||typeSize.isAccessibilitySize{return[.large]}"
            + "ifself==.fitted,content>0{return[.height(content),.large]}return[.medium,.large]}", "\(detents)")
        let modifier = try #require(AppSource.body(of: ["private struct SheetSizeModifier"], in: rule))
        #expect(modifier.contains("@Environment(\\.dynamicTypeSize) private var typeSize"), "\(modifier)")
        let body = Self.squeezed(try #require(AppSource.body(of: ["private struct SheetSizeModifier", "func body(content: Content)"], in: rule)))
        #expect(body == "{content.environment(\\.fitSheet,{fitted=$0}).presentationDetents(size.detents(at:typeSize,content:fitted))"
            + ".presentationBackground(Theme.background).closesForArrival(size==.fitted?.stays:.closes)}", "\(body)")
        let entry = Self.squeezed(try #require(AppSource.body(of: ["func sheetSize(_ size: SheetSize) -> some View"], in: rule)))
        #expect(entry == "{modifier(SheetSizeModifier(size:size))}", "\(entry)")
    }

    /// Every sheet of the App goes through the rule in the closure that makes its content, so
    /// each sheet says where it opens how tall it is; the same content has the same size
    /// wherever it opens. A new sheet joins `everySheet` with its size.
    @Test func everySheetTakesItsSizeFromTheRule() throws {
        var sheets: [String] = []
        for path in Self.files {
            let code = try Self.code(path)
            for content in Self.sheetContents(in: code) {
                let sizes = Self.sizes(in: content)
                let branches = Self.branches(of: content)
                let shown = Self.shownView(in: content, file: code) ?? "?"
                let own = Self.mapsOwn.contains(shown)
                #expect(sizes.count == branches.count || own && sizes.isEmpty,
                        "\(path): \(branches.count) way(s) to show this sheet and \(sizes.count) size(s) from the rule: \(content)")
                let size = sizes.first ?? (own ? "(the map's own)" : "-")
                sheets.append("\(URL(fileURLWithPath: path).lastPathComponent): \(shown) \(size)")
            }
        }
        #expect(sheets.sorted() == Self.everySheet, "\(sheets.sorted())")
    }

    /// A sheet at half height scrolls its content, so nothing is cut there: the view of every
    /// `.short` sheet is a scroll view, a list or a form. The purchase sheet, as high as its content, scrolls too: on a small
    /// iPhone its content may be higher than the screen, and it is what `fitsSheet()` measures.
    @Test func everyShortSheetScrolls() throws {
        var short: Set<String> = []
        for path in Self.files {
            let code = try Self.code(path)
            for content in Self.sheetContents(in: code) where Self.sizes(in: content) != [".page"] && !Self.sizes(in: content).isEmpty {
                short.insert(try #require(Self.shownView(in: content, file: code), "\(path): \(content)"))
            }
        }
        #expect(short == ["AdjustProposalView", "AnalysisDetailsSheet", "AnalysisSummarySheet", "AssetDetailView",
                          "EarthTripSheet", "LearnMoreSheet", "PassportSheetView", "SortedSheet", "UnlockSheet", "VoyageNeedsSheet"], "\(short.sorted())")
        // The passport's sheet is a frame around one of several lists: the ones it shows at half height are read by name.
        let passport = ["PassportCountryList", "PassportContinentList", "PassportHomeList", "PassportTransferList", "PassportQuestion"]
        for view in short.subtracting(["PassportSheetView"]).sorted() + passport {
            let body = try #require(try Self.body(ofView: view), "no body of \(view)")
            #expect(["ScrollView {", "List {", "Form {"].contains { body.contains($0) }, "\(view) does not scroll at half height: \(body)")
        }
    }

    /// Heights only through the rule: `.presentationDetents` in `SheetSize` alone, and in the
    /// map's two sheets (`mapsOwn`). No drag indicator of the App's own: the system shows one
    /// where a sheet has two heights. The ground is the rule's, solid for every sheet (A159 point 8, 17.12.2026: as glass
    /// at half height the grey lines of "Analyse" and "Anpassen" read 2.7 to 3.9:1 over photos); the photo view keeps its
    /// two of its own (over the black viewer the glass lost the text's contrast first, UI run 43773339053), and the map's
    /// sheet its one (over the blue sea its grey text fell below 4.5:1, senior check S-37, 1.12.2026).
    @Test func heightsIndicatorAndGroundAreTheRulesOrTheSystems() throws {
        var mapsHeights: [String] = []
        for path in Self.files {
            let code = try Self.code(path)
            let own = Self.mapsOwn.compactMap { AppSource.body(of: ["struct \($0): View"], in: code) }
                .flatMap { AppSource.calls(of: "presentationDetents(", in: $0) }
            mapsHeights += own
            let detents = AppSource.calls(of: "presentationDetents(", in: code)
            #expect(detents.count - own.count == (path == Self.rule ? 1 : 0), "\(path) sets a sheet's heights by hand: \(detents)")
            #expect(AppSource.calls(of: "presentationDragIndicator(", in: code).isEmpty, "\(path) has a drag indicator of its own")
            let grounds = AppSource.calls(of: "presentationBackground(", in: code)
            let solid = switch path {
            case "App/Albumist/Views/PhotoViewer.swift": ["Theme.background", "Theme.background"]
            case "App/Albumist/Map/World/WorldMapSheet.swift", Self.rule: ["Theme.background"]
            // No sheet: the passport's moment lies over the start page, which shows until its own dark ground has come up.
            case "App/Albumist/Views/Start/PassportMomentGate.swift": [".clear"]
            // No sheet either: the film from the start page's photo, under which that page stays (A204).
            case "App/Albumist/Views/Start/Stage/TravelStageFlight.swift": [".clear"]
            // Nor this: „Zeitreise ansehen“ comes up out of the settings, which show until its own dark room has come up (A195).
            case "App/Albumist/Views/Journey/JourneyPlaces.swift": [".clear"]
            default: [String]()
            }
            #expect(grounds == solid, "\(path): \(grounds)")
        }
        // The map's sheet: 42 %, 55 % at the accessibility text sizes (S-38), down to its edge (Fuchs' iPhone, 4.12.2026), its
        // height known to it (`WorldMapSheet.height`: the low list does not scroll, `theMapsSheetMovesByItsHead`).
        #expect(mapsHeights.sorted() == ["[.medium, .large]", "[edgeHeight, lowHeight, .large], selection: height"])
    }

    /// The scan finds a sheet's content however it is opened (a binding with closures, an
    /// `onDismiss`, right after a name, a `content:` argument), names the view it shows also
    /// through a helper of the file, and sees a sheet without the rule; a size or a height
    /// written right after a name counts too. Content passed by name has no size of its own.
    @Test func theScanSeesEverySheetAndOneWithoutTheRule() {
        let code = """
        .sheet(isPresented: Binding(get: { a != nil }, set: { if !$0 { a = nil } })) {
            NavigationRoot { Foo(x: "{") }
        }
        .sheet(item: $b, onDismiss: { done() }) { item in helper(item).sheetSize(.short) }
        content.sheet(isPresented: $c) { shown.sheetSize(.page) }
        .sheet(isPresented: $d, onDismiss: done, content: { Qux(y: "}").sheetSize(.short) })
        .sheet(item: $e, content: makeSheet)
        func helper(_ item: Int) -> some View { Bar(item).sheetSize(.page) }
        private var shown: some View { Baz().presentationDetents([.medium]) }
        """
        let contents = Self.sheetContents(in: code)
        #expect(contents.count == 5, "\(contents)")
        guard contents.count == 5 else { return }
        #expect(AppSource.calls(of: "sheetSize(", in: contents[0]).isEmpty)
        #expect(AppSource.calls(of: "sheetSize(", in: contents[1]) == [".short"])
        #expect(AppSource.calls(of: "sheetSize(", in: contents[2]) == [".page"])
        #expect(AppSource.calls(of: "sheetSize(", in: contents[3]) == [".short"])
        #expect(contents[4] == "makeSheet")
        #expect(Self.shownView(in: contents[0], file: code) == "Foo")
        #expect(Self.shownView(in: contents[1], file: code) == "Bar")
        #expect(Self.shownView(in: contents[2], file: code) == "Baz")
        #expect(Self.shownView(in: contents[3], file: code) == "Qux")
        #expect(AppSource.calls(of: "presentationDetents(", in: code) == ["[.medium]"])
    }

    /// Every way a sheet can be shown brings its own size, and a sheet opened inside another
    /// sheet's content counts for itself (review T9 of H14's round 2): a size in one branch only
    /// passed as one size, and the inner sheet's size passed for the outer one, whose own size
    /// then read as two. A `switch` counts each case, branching inside a view of the content
    /// (`Group { if … }`) is one way, and the inner sheet is read as a sheet of its own.
    @Test func aSizeInOneBranchOnlyOrInsideAnotherSheetDoesNotCount() {
        let code = """
        .sheet(isPresented: $a) {
            if on { Foo().sheetSize(.short) } else { Bar() }
        }
        .sheet(isPresented: $b) {
            Outer().sheet(isPresented: $c) { Inner().sheetSize(.page) }
        }
        .sheet(isPresented: $d) {
            switch kind {
            case .one: One().sheetSize(.short)
            default: Two().sheetSize(.page)
            }
        }
        .sheet(isPresented: $e) {
            Group { if on { Foo() } else { Bar() } }.sheetSize(.short)
        }
        """
        let contents = Self.sheetContents(in: code)
        #expect(contents.count == 5, "\(contents)")
        guard contents.count == 5 else { return }
        // A size in one branch of two: one size for two ways to show it.
        #expect(Self.branches(of: contents[0]).count == 2, "\(Self.branches(of: contents[0]))")
        #expect(Self.sizes(in: contents[0]) == [".short"])
        // The outer sheet has no size of its own; the inner one is its own sheet.
        #expect(Self.branches(of: contents[1]).count == 1)
        #expect(Self.sizes(in: contents[1]).isEmpty, "\(Self.sizes(in: contents[1]))")
        #expect(Self.sizes(in: contents[2]) == [".page"])
        // A `switch`: each case is a way, and both bring a size.
        #expect(Self.branches(of: contents[3]).count == 2, "\(Self.branches(of: contents[3]))")
        #expect(Self.sizes(in: contents[3]) == [".short", ".page"])
        // Branching inside a view of the content is one way, with one size after it.
        #expect(Self.branches(of: contents[4]).count == 1, "\(Self.branches(of: contents[4]))")
        #expect(Self.sizes(in: contents[4]) == [".short"])
    }

    // MARK: Reading sheets

    /// The content of every `sheet(` call in `code`, as written: the closure after its arguments,
    /// or its `content:` argument (a closure, or what is passed by name); also one written right
    /// after a name (`view.sheet(`).
    static func sheetContents(in code: String) -> [String] {
        let masked = Array(AppSource.code(code).unicodeScalars)
        let kept = Array(code.unicodeScalars)
        return AppSource.callSites(of: "sheet(", in: code).compactMap { site in
            var index = site.offset + "sheet(".unicodeScalars.count
            var depth = 1
            var argument: Int?
            while index < masked.count, depth > 0 {
                if "([{".unicodeScalars.contains(masked[index]) { depth += 1 }
                if ")]}".unicodeScalars.contains(masked[index]) { depth -= 1 }
                // `content:` among the call's own arguments, not inside one of them.
                if depth == 1, argument == nil, Self.isLabel("content:", at: index, in: masked) {
                    argument = Self.skipSpace(from: index + "content:".unicodeScalars.count, in: masked)
                }
                index += 1
            }
            let trailing = Self.skipSpace(from: index, in: masked)
            if trailing < masked.count, masked[trailing] == "{" { return Self.closure(at: trailing, masked: masked, kept: kept) }
            guard let argument, argument < masked.count else { return nil }
            if masked[argument] == "{" { return Self.closure(at: argument, masked: masked, kept: kept) }
            return String(String.UnicodeScalarView(kept[argument..<Self.argumentEnd(from: argument, in: masked)]))
        }
    }

    /// The closure that opens at `open`, as written.
    private static func closure(at open: Int, masked: [Unicode.Scalar], kept: [Unicode.Scalar]) -> String? {
        var depth = 0
        for index in open..<masked.count {
            if masked[index] == "{" { depth += 1 }
            if masked[index] == "}" {
                depth -= 1
                if depth == 0 { return String(String.UnicodeScalarView(kept[open...index])) }
            }
        }
        return nil
    }

    /// Where an argument that starts at `start` ends: at the "," or ")" after it, outside brackets.
    private static func argumentEnd(from start: Int, in masked: [Unicode.Scalar]) -> Int {
        var depth = 0
        for index in start..<masked.count {
            if "([{".unicodeScalars.contains(masked[index]) { depth += 1 }
            if ")]}".unicodeScalars.contains(masked[index]) {
                if depth == 0 { return index }
                depth -= 1
            }
            if masked[index] == ",", depth == 0 { return index }
        }
        return masked.count
    }

    /// `label` (such as "content:") starts at `index`, and not as the end of a longer name.
    private static func isLabel(_ label: String, at index: Int, in masked: [Unicode.Scalar]) -> Bool {
        let wanted = Array(label.unicodeScalars)
        guard index + wanted.count <= masked.count, Array(masked[index..<(index + wanted.count)]) == wanted else { return false }
        return index == 0 || !isWordScalar(masked[index - 1])
    }

    private static func skipSpace(from index: Int, in masked: [Unicode.Scalar]) -> Int {
        var index = index
        while index < masked.count, CharacterSet.whitespacesAndNewlines.contains(masked[index]) { index += 1 }
        return index
    }

    /// The view a sheet's content shows: the first type it makes (`Name(` or `Name {`) other
    /// than the stack around it, else the first helper of the file it calls (`func name(` or
    /// `var name: some View`), read the same way.
    static func shownView(in content: String, file: String, depth: Int = 0) -> String? {
        let masked = Array(AppSource.code(content).unicodeScalars)
        let wrappers: Set<String> = ["NavigationRoot", "Task", "Binding"]
        var words: [(word: String, next: Unicode.Scalar?)] = []
        var index = 0
        while index < masked.count {
            guard Self.isWordScalar(masked[index]) else { index += 1; continue }
            let start = index
            while index < masked.count, Self.isWordScalar(masked[index]) { index += 1 }
            let word = String(String.UnicodeScalarView(masked[start..<index]))
            var after = index
            while after < masked.count, CharacterSet.whitespaces.contains(masked[after]) { after += 1 }
            let previous = start > 0 ? masked[start - 1] : nil
            // A member (`.short`, `model.x`) and an attribute (`@MainActor () -> Void`) are never the view.
            if previous != ".", previous != "@" { words.append((word, after < masked.count ? masked[after] : nil)) }
        }
        if let type = words.first(where: { $0.word.first?.isUppercase == true && !wrappers.contains($0.word) && ($0.next == "(" || $0.next == "{") }) {
            return type.word
        }
        guard depth < 2 else { return nil }
        for (word, _) in words where word.first?.isLowercase == true {
            for declaration in ["func \(word)(", "var \(word): some View"] {
                if let helper = AppSource.body(of: [declaration], in: file) {
                    return shownView(in: helper, file: file, depth: depth + 1)
                }
            }
        }
        return nil
    }

    private static func isWordScalar(_ scalar: Unicode.Scalar) -> Bool {
        CharacterSet.alphanumerics.contains(scalar) || scalar == "_"
    }

    /// The `body` of the view `name`, wherever in the App it is declared, in code only.
    static func body(ofView name: String) throws -> String? {
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            let code = AppSource.code(try AppSource.read(path))
            for declaration in ["struct \(name): ", "struct \(name) {"] where code.contains(declaration) {
                if let body = AppSource.body(of: [declaration, "var body: some View"], in: code) { return body }
            }
        }
        return nil
    }
}

extension SheetSizeSourceTests {
    /// The map's sheet asks the system to grow before its list scrolls (Fuchs' iPhone, 2.12.2026, I-06: "lässt sich nicht
    /// ziehen"; on the Mac a pull scrolled the list inside the low sheet, which never grew, Mac proof 46836403166). On its
    /// own that did not do it (`theMapsSheetMovesByItsHead`). The pull itself is `WorldMapUITests.sheetMoves`.
    @Test func theMapsSheetGrowsBeforeItScrolls() throws {
        let code = try Self.code("App/Albumist/Map/World/WorldMapSheet.swift")
        let sheet = try #require(AppSource.body(of: ["struct WorldMapSheet: View"], in: code))
        #expect(AppSource.calls(of: "presentationContentInteraction(", in: sheet) == [".resizes"])
        #expect(AppSource.calls(of: "presentationContentInteraction(", in: code) == [".resizes"], "one place only")
    }

    /// Fuchs' iPhone, 2.12.2026, 18:15, with `.resizes` in the build: the sheet still moved only "wenn ich ganz genau den
    /// kleinen Schieber erwische". All of it was one list, and a pull on it went to the list. Now the head (title,
    /// numbers, the one main button) stands above the list, outside it, where a pull moves the sheet as the grabber
    /// does; only at the accessibility text sizes, where the head can be taller than the low sheet (S-38), it scrolls
    /// with the list. The list under the head scrolls only at the sheet's full height, or with VoiceOver or Switch
    /// Control: low, a pull on it moves the sheet (Mac proof 46935504623: the list scrolled in the low sheet). The pulls
    /// themselves are `WorldMapUITests.sheetMoves` (by the title, by the main button and by a trip).
    @Test func theMapsSheetMovesByItsHead() throws {
        let code = try Self.code("App/Albumist/Map/World/WorldMapSheet.swift")
        let content = try #require(AppSource.body(of: ["struct WorldMapSheet: View", "@ViewBuilder private var content"], in: code))
        let squeezed = Self.squeezed(content)
        let ordinary = try #require(squeezed.range(of: "}else{VStack(alignment:.leading,spacing:0){VStack(alignment:.leading,spacing:Theme.Spacing.m){head}"))
        let list = "ScrollView{VStack(alignment:.leading,spacing:Theme.Spacing.m){list}"
        #expect(squeezed.range(of: list, range: ordinary.upperBound..<squeezed.endIndex) != nil, "the list under the head")
        #expect(AppSource.calls(of: "scrollDisabled(", in: content) == ["stand != .full && !voiceOver && !switchControl"],
                "low or at its edge, the list keeps still")
        // K-MAP2 (#98 full run 47416295807): at the edge only the title's line, cut from the top, and no list.
        #expect(squeezed.contains(".frame(height:stand==.edge?Self.edgeHeight(titleLine:titleLine):nil,alignment:.top).clipped()"))
        #expect(squeezed.contains("ifstand!=.edge{ScrollView{"))
        let height = try #require(AppSource.body(of: ["private extension WorldMapSheet", "var height: Binding<PresentationDetent>"], in: code))
        #expect(Self.squeezed(height) == "{Binding(get:{stand==.full?.large:stand==.edge?edgeHeight:lowHeight},"
                + "set:{stand=$0==.large?.full:$0==edgeHeight?.edge:.low})}", "\(height)")
        #expect(squeezed.hasPrefix("{iftypeSize.isAccessibilitySize{ScrollView{VStack(alignment:.leading,spacing:Theme.Spacing.m){headlist}"))
        // At its edge the head is taller than the sheet: it stands from the top, its title in sight, and the map learns
        // where the sheet's top is (Fuchs' iPhone, 4.12.2026: pulled down only the edge stays).
        let sheetContent = try #require(AppSource.body(of: ["struct WorldMapSheet: View", "private var sheetContent"], in: code))
        #expect(sheetContent.contains(".frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)"), "\(sheetContent)")
        #expect(sheetContent.contains(".onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top.y = $0 }"))
        let stand = try Self.code("App/Albumist/Map/World/WorldMapSheet+Stand.swift")
        let edge = try #require(AppSource.body(of: "static func edgeHeight(titleLine: CGFloat) -> CGFloat", in: stand))
        #expect(Self.squeezed(edge) == "{Theme.Spacing.xl+titleLine+Theme.Spacing.m}", "the grabber and the title's line")
        let body = try #require(AppSource.body(of: ["struct WorldMapSheet: View", "var body: some View"], in: code))
        #expect(Self.squeezed(body).hasPrefix("{sheetContent."), "the sheet shows its head and list")
        // Each head has the title and the one main button; each list neither (the screens: an extension of the sheet).
        let heads = ["@ViewBuilder private var home": "\"worldmap.countryList\"",
                     "@ViewBuilder private func country(": "mainButton(\"Alle Fotos ansehen\"",
                     "@ViewBuilder private func tripView(": "playButton(trip, locked:",
                     "@ViewBuilder private func placeView(": "storyButton(trip, places: [index])"]
        for (head, button) in heads {
            let part = try #require(AppSource.body(of: ["extension WorldMapSheet", head], in: code), "\(head)")
            #expect(part.contains("header(") && part.contains(button), "\(head)")
        }
        for list in ["@ViewBuilder private var homeList", "@ViewBuilder private func countryList(", "@ViewBuilder private func tripList(",
                     "@ViewBuilder private func placeList("] {
            let part = try #require(AppSource.body(of: ["extension WorldMapSheet", list], in: code), "\(list)")
            #expect(!part.contains("header(") && !part.contains("mainButton("), "\(list)")
        }
    }
}
