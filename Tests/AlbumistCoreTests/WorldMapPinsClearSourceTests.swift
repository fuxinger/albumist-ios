import Foundation
import Testing
import AlbumistTestSupport

/// The map's pins stay clear of each other and of the bar over the map (Fuchs' iPhone, 4.12.2026: the bar's "Deine Welt"
/// covered a region's pin, and the group "2 Weltgegenden" covered another region's). The gap: no test had looked where
/// the pins stand on the screen. The numbers are `MapScreenTests` on Linux, the screen `WorldMapUITests.pinsStayClear`;
/// this checks that the app uses them and measures a pin as it draws it.
@Suite("World map pins clear of each other and of the bar")
struct WorldMapPinsClearSourceTests {
    static func code(_ path: String) throws -> String {
        AppSource.code(try AppSource.read(path), keepStrings: true)
    }

    /// The camera frames between the bar and the sheet on Apple's flat map, and the pins are grouped by their marks.
    @Test func theMapFramesBetweenTheBarAndTheSheetAndGroupsByTheMarks() throws {
        let view = try Self.code("App/Albumist/Map/World/WorldMapView.swift")
        let regroup = try #require(AppSource.body(of: "private func regroup", in: view))
        #expect(regroup.contains("MapPins.onScreen(pins, in: rect, frame: screen)"), "\(regroup)")
        #expect(regroup.contains("measure.size(pin, members: members, total: total, typeSize: typeSize)"), "\(regroup)")
        // K-MAP1: grouped for the screen between the bar and the sheet, so no pin is put under either.
        #expect(regroup.contains("let screen = self.screen(sheet: target ?? resting)"), "\(regroup)")
        #expect(!view.contains("onGlobe("), "the globe groups by middles 44 points apart, not by names 120 to 180 wide")
        #expect(!view.contains(".region("), "a region's middle latitude is not the middle of what MapKit draws")
        // Z42: the map keeps the low sheet's height free for Apple's logo and legal link; MapKit frames above it and
        // says what it shows for either part, made the whole screen again (`MapLegalPaddingTests`).
        #expect(view.contains(".safeAreaPadding(.bottom, legalPadding)"))
        #expect(view.contains("MapScreen.screenRect(seen: WorldMapCamera.screenRect(context.rect), frame: screen(sheet: resting), padding: legalPadding)"))
        let show = try #require(AppSource.body(of: "private func show(", in: view))
        #expect(show.contains("MapScreen.rect(showing: coordinates, in: screen(sheet: target), margin: WorldMapCamera.pinMargin,"))
        #expect(show.contains("MapScreen.safeAreaRect(for: rect, frame: screen(sheet: target), padding: legalPadding)"))
        #expect(show.contains("MapCameraPosition.rect(WorldMapCamera.mapRect(framed))"))
        // The bar's end is measured; the sheet's top too, where it stands.
        #expect(view.contains(".onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { barBottom = $0 }"))
        let screen = try #require(AppSource.body(of: "private func screen(sheet target: WorldMapSheet.Stand)", in: view))
        #expect(screen.contains("if target == stand, let y = sheetTop.y"), "\(screen)")
        // All trips: the pins of every level above the places, so whichever level the width calls for stands whole.
        let all = try #require(AppSource.body(of: "private func showAll", in: view))
        #expect(all.contains("summary.pins.filter { $0.level != .place }"), "\(all)")
    }

    /// A pin at the sheet's edge brings the sheet up to show what it chose; "Alle Reisen" leaves it where it is.
    @Test func aChosenPinBringsTheSheetUpFromItsEdge() throws {
        let view = try Self.code("App/Albumist/Map/World/WorldMapView.swift")
        let perform = try #require(AppSource.body(of: "private func perform", in: view))
        #expect(AppSource.calls(of: "raiseSheet(", in: perform).count == 3, "country, trip and place: \(perform)")
        let all = try #require(AppSource.body(of: "private func showAll", in: view))
        #expect(!all.contains("raiseSheet"))
        // Second check 4.12.2026 (M1): the top measured at the edge no longer holds once the sheet comes up; the map
        // frames for the low sheet's estimate until the sheet has measured itself again (`WorldMapUITests.sheetMoves`).
        let raise = try #require(AppSource.body(of: "private func raiseSheet()", in: view))
        #expect(raise.filter { !$0.isWhitespace } == "{guardstand==.edgeelse{return}sheetTop.y=nilstand=.low}", "\(raise)")
    }

    /// The pin draws itself with `WorldMapPinLayout` and is measured with it: the two cannot drift apart.
    @Test func aPinIsMeasuredAsItIsDrawn() throws {
        let view = try Self.code("App/Albumist/Map/World/WorldMapView.swift")
        let label = try #require(AppSource.body(of: ["struct WorldMapPin", "@ViewBuilder private var label"], in: view))
        let parts = ["HStack(spacing: WorldMapPinLayout.capsuleSpacing)", "cover(side: WorldMapPinLayout.capsulePhoto)",
                     ".padding(.leading, WorldMapPinLayout.capsuleLeading).padding(.trailing, WorldMapPinLayout.capsuleTrailing)",
                     ".frame(minHeight: WorldMapPinLayout.minimumSide)", "VStack(spacing: WorldMapPinLayout.circleSpacing)",
                     ".frame(width: WorldMapPinLayout.circle, height: WorldMapPinLayout.circle)", "cover(side: WorldMapPinLayout.circle)",
                     ".padding(.horizontal, WorldMapPinLayout.captionHorizontal).padding(.vertical, WorldMapPinLayout.captionVertical)",
                     ".frame(maxWidth: WorldMapPinLayout.captionMaxWidth)", ".font(.subheadline.weight(.semibold))",
                     ".font(.caption.weight(.semibold))"]
        for part in parts { #expect(label.contains(part), "\(part)") }
        #expect(AppSource.calls(of: "Text(verbatim:", in: label).filter { $0 == "shownName" }.count == 2, "both names as measured")
        let pin = try #require(AppSource.body(of: ["struct WorldMapPin", "var body"], in: view))
        #expect(pin.contains(".dynamicTypeSize(...DynamicTypeSize.xxxLarge)"))

        let measure = try Self.code("App/Albumist/Map/World/WorldMapPinMeasure.swift")
        let size = try #require(AppSource.body(of: "func size(_ pin: MapPin, members: Int, total: Int, typeSize: DynamicTypeSize)", in: measure))
        #expect(size.contains("WorldMapPinText.shownName(of: pin, members: members, total: total)"))
        // A159 point 9: a group of world regions says its countries, as a group of countries does; no "Weltgegenden".
        let shown = try #require(AppSource.body(of: ["struct WorldMapPin", "private var shownName"], in: view))
        #expect(shown.contains("data.pinsByID[$1]?.count") && shown.contains("members: group.memberIDs.count, total: total"), "\(shown)")
        let text = try Self.code("App/Albumist/Map/World/WorldMapPinText.swift")
        let name = try #require(AppSource.body(of: "static func shownName", in: text))
        #expect(name.contains("case .worldRegion: members > 1 ? String(localized: \"\\(total) Länder\", bundle: bundle)"), "\(name)")
        #expect(!text.contains("Weltgegend") && !text.contains("Regionen"))
        for part in ["Parts.capsuleLeading + Parts.capsulePhoto + Parts.capsuleSpacing + Parts.capsuleTrailing", "Parts.minimumSide",
                     "2 * Parts.captionHorizontal", "Parts.captionMaxWidth", "Parts.circle + Parts.circleSpacing", "2 * Parts.captionVertical"] {
            #expect(size.contains(part), "\(part)")
        }
        let fonts = try #require(AppSource.body(of: "private func useFonts", in: measure))
        #expect(fonts.contains("min(typeSize, .xxxLarge)"), "the pin stops growing where its text does")
        #expect(fonts.contains("forTextStyle: .subheadline") && fonts.contains("forTextStyle: .caption1"))
    }
}
