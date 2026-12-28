import Foundation
import Testing
import AlbumistTestSupport

/// Apple's map comes over the globe when it is brought nearer (E30-133, Fuchs 23.12.2026: „Mann muss viel weiter rein zoomen können“).
/// It loads its pictures from Apple, so it follows the switch „Orte online genauer bestimmen“ like the map behind the button
/// (`WorldMapReleaseSourceTests`). Where it lies on the earth is `EarthLandingTests`, what the globe does with it `EarthModelTests`; the App
/// does not build on Linux, so its wiring is read here.
@Suite("Apple's map over the globe")
struct EarthMapSourceTests {
    static let folder = "App/Albumist/Map/Earth"
    static func map() throws -> String { try AppSource.read("\(folder)/EarthMap.swift") }

    /// One place makes it, after the question whether it may, and the answer is the switch itself.
    @Test func itFollowsTheSwitchForOnlinePlaces() throws {
        for path in AppSource.swiftFiles(under: Self.folder) where !path.hasSuffix("/EarthMap.swift") {
            let code = AppSource.code(try AppSource.read(path), keepStrings: true)
            #expect(!code.contains("import MapKit") && !code.contains("MKMapView("), "\(path)")
        }
        let source = try Self.map(), code = AppSource.code(source)
        let open = AppSource.code(try #require(AppSource.body(of: "private func open()", in: source)))
        let asked = try #require(open.range(of: "guard isAllowed, view == nil")), made = try #require(open.range(of: "MKMapView("))
        #expect(asked.upperBound < made.lowerBound && code.components(separatedBy: "MKMapView(").count == 2)
        #expect(code.contains("var isAllowed = false { didSet { if isAllowed != oldValue { isAllowed ? model.needsPicture() : close(atOnce: true) } } }"))
        let surface = AppSource.code(try AppSource.read("\(Self.folder)/EarthSurface.swift"))
        #expect(surface.contains("fingers.map.isAllowed = allowsMap") && surface.components(separatedBy: "isAllowed").count == 2)
        let stage = AppSource.code(try AppSource.read("\(Self.folder)/EarthStage.swift"))
        #expect(stage.contains("EarthSurface(model: earth, allowsMap: allowsMap,") && stage.contains("var allowsMap = false"))
        let screen = AppSource.code(try AppSource.read("\(Self.folder)/EarthScreen.swift"))
        #expect(screen.contains("allowsMap: model.settings.privacy.allowOnlineGeocoding, onTrip") && screen.components(separatedBy: "allowsMap").count == 3)
        // As near as the earth goes without the map, words say why, by the same switch.
        #expect(screen.contains("EarthLimitWords(allowsMap: model.settings.privacy.allowOnlineGeocoding)"))
        // Off, the map itself goes, not only its picture, and the page takes it along when it closes.
        let close = AppSource.code(try #require(AppSource.body(of: "private func close(atOnce: Bool)", in: source)))
        #expect(close.contains("view?.removeFromSuperview()") && close.contains("view = nil"))
        #expect(close.contains("model.mapChanged(isThere: false, atOnce: atOnce)"))
        #expect(AppSource.code(try #require(AppSource.body(of: "func stop()", in: source))).contains("close(atOnce: true)"))
        #expect(surface.contains("coordinator.map.stop()"))
    }

    /// It loads only where a trip is seen from near or fingers go nearer than that; the whole earth and the story load nothing.
    @Test func theWholeEarthLoadsNothing() throws {
        let source = try Self.map(), code = AppSource.code(source)
        #expect(code.contains("model.telling == nil && !model.isCovered && model.motion.aim.radius >= model.motion.frame.near * 0.98"))
        let follow = AppSource.code(try #require(AppSource.body(of: "private func follow(rests: Bool)", in: source)))
        #expect(follow.contains("if aim.radius > frame.near * 1.12, model.telling == nil { open() } else if rests { openSoon() }"))
        #expect(follow.contains("guard isSeen || aim.radius >= frame.near * 0.98"))
        #expect(code.components(separatedBy: " open()").count == 4, "a new way to make the map needs its own condition")
        let privacy = try AppSource.read("docs/PRIVACY.md")
        #expect(privacy.contains("beim Vergrößern kommt sie von selbst über die") && privacy.contains("für die ganze Erde lädt sie nichts"))
    }

    /// Seen only once it is drawn whole and online: until then, and offline, the globe stays as it was.
    @Test func itIsSeenOnlyOnceItIsDrawn() throws {
        let source = try Self.map(), code = AppSource.code(source)
        let drawn = AppSource.code(try #require(AppSource.body(of: "func mapViewDidFinishRenderingMap", in: source)))
        #expect(drawn.contains("guard fullyRendered, NetworkStatus.shared.isOnline, mapView === view") && drawn.contains("model.mapChanged(isThere: true)"))
        #expect(code.components(separatedBy: "mapChanged(isThere: true)").count == 2)
        #expect(AppSource.code(try #require(AppSource.body(of: "init(model: EarthModel)", in: source))).contains("container.alpha = 0"))
    }

    /// The fingers stay the globe's, so one hold leads from the whole earth to a street; the map draws no country of its own in a colour, so
    /// no disputed area gets one, and nobody's position is asked for.
    @Test func theMapIsOnlyAPicture() throws {
        let code = AppSource.code(try Self.map())
        #expect(code.contains("(map.isScrollEnabled, map.isZoomEnabled, map.isRotateEnabled, map.isPitchEnabled) = (false, false, false, false)"))
        #expect(code.contains("(map.showsCompass, map.showsScale, map.showsUserLocation) = (false, false, false)"))
        for drawn in ["addOverlay", "MKPolygon", "MKPolyline", "CLLocationManager"] { #expect(!code.contains(drawn), "\(drawn)") }
        // Apple's link has to work: the one thing on the map a finger reaches.
        let surface = AppSource.code(try AppSource.read("\(Self.folder)/EarthSurface.swift"))
        #expect(surface.contains("return link(point, event) ?? self") && surface.contains("map?.legalLink(at: point, with: event)"))
        #expect(surface.contains("!(own is UITapGestureRecognizer) || touch.view === own.view"), "a tap on the link means the earth too")
        let link = AppSource.code(try #require(AppSource.body(of: "func legalLink(at point: CGPoint, with event: UIEvent?) -> UIView?", in: try Self.map())))
        #expect(link.contains("model.landing == 1, Self.legalRoom(in: model.motion.frame).contains(point)"))
        #expect(link.contains("return view.hitTest(point, with: event)"))
    }

    /// From the globe to the map nothing blinks or pales (critique 24.12.2026, M3 and M5): the globe's photos cover fully until only the map is
    /// left, and the map's come in that picture; the map has no safe area, whose blur ended in a hard line right across the screen.
    @Test func thePhotosLeadThroughTheChange() throws {
        let stage = AppSource.code(try AppSource.read("\(Self.folder)/EarthStage.swift")), source = try Self.map(), code = AppSource.code(source)
        #expect(stage.contains(".opacity(earth.isFaded || earth.landing == 1 ? 0 : 1)") && !stage.contains("1 - earth.landing"))
        let follow = AppSource.code(try #require(AppSource.body(of: "private func follow(rests: Bool)", in: source)))
        #expect(follow.contains("showPins(model.landing == 1 || wasLast)") && follow.contains("showPins(false)"))
        #expect(code.contains("view.isSeen = showsPins") && code.contains("content?.isHidden = !isSeen"))
        // Under the title the map is cut off sharply; the veil knows that it is there (`EarthLandingTests.theVeilCoversTheMapsEdge`).
        #expect(stage.contains("EarthFrame.veil(under: earth.titleBottom, landing: earth.landing)"))
    }

    /// The dates of a trip break after a dot, never before it, on the card and under its photo at the largest text (Mac proof 51496397766).
    @Test func aLineNeverBeginsWithADot() throws {
        let words = try AppSource.read("\(Self.folder)/EarthWords.swift")
        #expect(words.contains(#"replacingOccurrences(of: " · ", with: "\u{00A0}· ")"#))
        for file in ["EarthCards", "EarthTripSheet"] {
            let code = AppSource.code(try AppSource.read("\(Self.folder)/\(file).swift"))
            #expect(code.contains("var line: String { EarthWords.line(card, of: trip) }"), "\(file)")
        }
    }

    /// Over Apple's map by night clear glass takes the grey of the houses, and light words on it had 2.2 : 1 (critique 24.12.2026, S2): whatever
    /// stands over the map has the tinted one. The words over the globe alone (`EarthLandWords`, `EarthLimitWords`) are never there with it.
    @Test func theButtonsCanBeReadOverTheMap() throws {
        let source = try AppSource.read("\(Self.folder)/EarthTools.swift")
        for part in ["struct EarthTools: View", "private struct EarthToolLook: ViewModifier"] {
            let code = AppSource.code(try #require(AppSource.body(of: part, in: source)))
            #expect(!code.contains(".glassEffect(") && code.contains("EarthGlass(isInteractive:") && code.contains("isOverMap: isOverMap"), "\(part)")
        }
        #expect(AppSource.code(source).contains("isOverMap && scheme == .dark ? Glass.regular.tint(EarthStyle.veilByNight.opacity(0.6)) : .regular"))
        let compass = AppSource.code(try AppSource.read("\(Self.folder)/EarthCompass.swift"))
        #expect(!compass.contains(".glassEffect(") && compass.contains("isOverMap: earth.landing > 0"))
    }

    /// VoiceOver zooms too, and finds Apple's link (critique 24.12.2026, M11).
    @Test func voiceOverZoomsAndFindsTheLink() throws {
        let source = try AppSource.read("\(Self.folder)/EarthStage.swift"), stage = AppSource.code(source)
        #expect(stage.contains(".accessibilityZoomAction { earth.step(nearer: $0.direction == .zoomIn) }"))
        #expect(stage.contains("if earth.landing == 1, !earth.isUnfolded { EarthLegalLink(earth: earth) }"))
        let link = AppSource.code(try #require(AppSource.body(of: "private struct EarthLegalLink: View", in: source)))
        #expect(link.contains("EarthMap.linkRoom(in: earth.motion.frame)") && link.contains(".accessibilityAddTraits(.isLink)"))
        #expect(link.contains(".allowsHitTesting(false)"), "the tap goes through to the map")
    }

    /// The globe rolls out as flat as Apple's map is, so that must be the flat one, and the earth's picture must know how flat it is: its
    /// numbers reach the shader field by field, in the same order (a value more on one side only would shift all after it).
    @Test func bothAreAsFlat() throws {
        #expect(AppSource.code(try Self.map()).contains("MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)"))
        let shader = try AppSource.read("\(Self.folder)/EarthShader.swift"), renderer = try AppSource.read("\(Self.folder)/EarthRenderer.swift")
        let metal = try #require(shader.components(separatedBy: "struct EarthUniforms {").last?.components(separatedBy: "};").first)
        let fields = metal.split(separator: "\n").compactMap { line -> String? in
            let words = line.split(separator: ";")[0].split(separator: " ")
            return line.contains(";") && words.count == 2 ? "\(words[1]):\(words[0].dropFirst(5))" : nil
        }
        let swift = AppSource.code(try #require(AppSource.body(of: "struct Uniforms", in: renderer)))
        let own = swift.split(separator: "\n").filter { $0.contains("var ") }.flatMap { line -> [String] in
            let parts = line.split(separator: ":"), wide = parts[1].contains("SIMD4") ? "4" : parts[1].contains("SIMD2") ? "2" : ""
            return parts[0].replacingOccurrences(of: "var", with: "").split(separator: ",").map { "\($0.trimmingCharacters(in: .whitespaces)):\(wide)" }
        }
        #expect(fields == own && fields.count == 14 && fields.last == "sheet:4", "\(fields) \(own)")
        let size = fields.map { Int($0.split(separator: ":", omittingEmptySubsequences: false)[1]) ?? 1 }.reduce(0, +)
        #expect(size % 4 == 0 && AppSource.code(renderer).contains("rolled: Float(camera.flat)") && shader.contains("if (u.rolled > 0.0)"))
    }
}
