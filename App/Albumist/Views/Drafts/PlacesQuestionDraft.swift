import SwiftUI
import UIKit
import AlbumistCore
import AlbumistWorldMap

/// Draft of point 3 of the app review A159 (Fuchs 17.12.2026, E30-90, changes E30-20), second version after the blind
/// critique (d2/kritik-p3.md): Albumist starts without the question „Wie genau sollen deine Orte sein?“, on the safe way
/// (countries and regions, nothing leaves the iPhone). Once the home question is answered, the question comes under the
/// newest trip, in place of the offline note: the same trip twice on the small map drawn from the offline map
/// (`LocatorWindow`, nothing loads from the network), on the left as the area the iPhone knows, on the right with the
/// places of its photos joined as its route; under each side what it means, and the two answers. Only for the draft's
/// pictures (`DraftA159Probe`): nothing in the app sets `PlacesQuestionDraft.shown`, so the start page never shows it.
/// German only, as the film's probes (the words are the draft's, not yet in the catalog).
///
/// Before the choice the iPhone knows the trip's region and where its photos were taken, not its towns (they come from
/// Apple's map service, which is the question): so the right side shows the places as points without names. Their
/// names are what comes after „Mit Städten“: first for this trip, then little by little for the others.
@MainActor
enum PlacesQuestionDraft {
    /// The trip the card shows; set by the probe only.
    static var shown: Example?
    /// Where the card is: the question, the towns of this trip looked up after „Mit Städten“, or found.
    static var stage = Stage.question

    enum Stage {
        case question, searching, found
    }

    struct Example {
        var cover: UIImage?
        /// The trip's name as the iPhone knows it without Apple's map service: its region, or its country when it went
        /// through several (the offline map's own names, set by `prepare`).
        var name: String
        /// The trip's time.
        var when: String
        /// The places where its photos were taken, in the trip's order (worked out on the iPhone).
        var places: [GeoCoordinate]
        /// „4 Orte“, „1 Ort“ (the catalog's plural in the build).
        var placesText: String
        /// The places' towns, only for the picture after „Mit Städten“.
        var towns: [String] = []
        /// The regions the places lie in, from the offline map (`prepare`).
        var regionRings: [[GeoCoordinate]] = []
        /// The countries as the travel atlas draws them (`prepare`).
        var outlines: [AtlasOutlines.Country] = []

        /// The part of the world both pictures show: the places in the middle with room round them, at least 160 km.
        var window: LocatorWindow {
            let latitudes = places.map(\.latitude), longitudes = places.map(\.longitude)
            let south = latitudes.min() ?? 0, north = latitudes.max() ?? 0
            let west = longitudes.min() ?? 0, east = longitudes.max() ?? 0
            let center = GeoCoordinate(latitude: (south + north) / 2, longitude: (west + east) / 2)
            let tall = (north - south) * 111.32
            let wide = (east - west) * 111.32 * cos(center.latitude * .pi / 180)
            return LocatorWindow(center: center, widthKilometers: max(max(tall, wide) * 1.5 + 60, 160))
        }

        /// The places drawn as points: all of them up to 12, else 12 spread over the trip.
        var shownPlaces: [GeoCoordinate] {
            guard places.count > 12 else { return places }
            return (0..<12).map { places[$0 * (places.count - 1) / 11] }
        }

        /// The corner for the small cover photo: away from where the places lie.
        var coverCorner: Alignment {
            let side = 100.0
            let points = shownPlaces.map { window.point($0, side: side) }
            let x = points.map { $0.x }.reduce(0, +) / Double(max(points.count, 1))
            let y = points.map { $0.y }.reduce(0, +) / Double(max(points.count, 1))
            switch (x > side / 2, y > side / 2) {
            case (true, true): return .topLeading
            case (true, false): return .bottomLeading
            case (false, true): return .topTrailing
            case (false, false): return .bottomTrailing
            }
        }
    }

    /// The countries and the regions of the places from the offline map, before the pictures are drawn; the name the
    /// iPhone gives the trip without towns: its region when all places lie in one, else its country. The offline map's
    /// own lookup, as the app's names without Apple's map service.
    static func prepare(_ example: Example) async -> Example {
        var example = example
        example.outlines = await AtlasOutlines.shared.load(from: nil)
        let places = example.places
        let known = await Task.detached(priority: .userInitiated) { () -> (name: String?, rings: [[GeoCoordinate]]) in
            guard let map = try? WorldMapResource.load() else { return (nil, []) }
            let matches = places.map { map.lookup($0) }
            var seen = Set<Int>()
            var regions: [OfflineWorldMap.Region] = []
            for match in matches {
                if let region = match.region, seen.insert(region.index).inserted { regions.append(region) }
            }
            let rings = regions.flatMap { map.outline(of: $0, minimumStepDegrees: 0.01) }
            let name = regions.count == 1 ? regions.first?.nameDE : matches.first?.country?.nameDE
            return (name, rings)
        }.value
        if let name = known.name { example.name = name }
        example.regionRings = known.rings
        return example
    }
}

/// The card's place on the start page: under the newest trip, in place of the offline note (one question at a time:
/// „Dein Zuhause?“ stays at the top and comes first).
struct PlacesQuestionDraftSlot: View {
    var body: some View {
        if let example = PlacesQuestionDraft.shown {
            PlacesQuestionDraftCard(example: example, stage: PlacesQuestionDraft.stage)
                .padding(.horizontal, Theme.Spacing.l)
        }
    }
}

/// „Wie sollen deine Reisen aussehen?“: the same trip twice, each side one tap, with what it means under it.
struct PlacesQuestionDraftCard: View {
    let example: PlacesQuestionDraft.Example
    let stage: PlacesQuestionDraft.Stage
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Card {
            Label {
                Text(verbatim: title)
            } icon: {
                IconTile(systemName: "map.fill", tint: Theme.accent)
            }
            .font(.headline)
            .labelStyle(WholeWordsLabelStyle(alignment: .leading))
            .accessibilityAddTraits(.isHeader)
            switch stage {
            case .question:
                question
            case .searching:
                searching
            case .found:
                found
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("placesQuestion.card")
    }

    /// What goes to Apple with towns, in PRIVACY.md's words (critique M1).
    static let onlineMeaning = "Mit Städten erfährt Apples Kartendienst einzelne Aufnahmeorte, nie ein Foto."

    private var title: String {
        switch stage {
        case .question: "Wie sollen deine Reisen aussehen?"
        case .searching: "Städte werden gesucht"
        case .found: "Deine Reise mit ihren Städten"
        }
    }

    // MARK: The question

    /// Side by side at every size: the pictures hold no words. At the accessibility sizes the answers go under them,
    /// full width, each with what it means (critique M8).
    @ViewBuilder
    private var question: some View {
        if typeSize.isAccessibilitySize {
            HStack(alignment: .top, spacing: Theme.Spacing.m) {
                picture(online: false)
                picture(online: true)
            }
            answer(online: false)
            answer(online: true)
        } else {
            HStack(alignment: .top, spacing: Theme.Spacing.m) {
                column(online: false)
                column(online: true)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        Text(verbatim: "Später änderbar unter Einstellungen › Datenschutz.")
            .font(.footnote)
            .foregroundStyle(.noteText)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// One side: its picture, the trip's words and what the side means are one tap with its button under them.
    private func column(online: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Button {} label: {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    PlacesDraftMap(example: example, online: online)
                        .aspectRatio(1, contentMode: .fit)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: example.name)
                            .font(.subheadline.weight(.semibold))
                        Text(verbatim: online ? example.placesText : example.when)
                            .font(.footnote)
                            .foregroundStyle(.noteText)
                    }
                    meaning(online: online)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            Spacer(minLength: 0)
            choose(online: online)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func picture(online: Bool) -> some View {
        Button {} label: {
            PlacesDraftMap(example: example, online: online)
                .aspectRatio(1, contentMode: .fit)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHidden(true)
        .frame(maxWidth: .infinity)
    }

    private func answer(online: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            meaning(online: online)
            choose(online: online)
        }
    }

    /// What a side means, beside its symbol: on the left that nothing leaves the iPhone, on the right what goes to Apple
    /// (PRIVACY.md, „Externe Dienste“: single places, never a photo).
    private func meaning(online: Bool) -> some View {
        Label {
            Text(verbatim: online ? Self.onlineMeaning : "Bleibt auf dem iPhone")
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: online ? "map" : "lock.iphone")
                .foregroundStyle(.noteText)
        }
        .font(.footnote)
        .labelStyle(WholeWordsLabelStyle(alignment: .leading))
    }

    /// The side's button, with all the side says for VoiceOver before it is tapped (critique M3).
    private func choose(online: Bool) -> some View {
        Button {} label: {
            Text(verbatim: online ? "Mit Städten" : "Ohne Städte")
        }
        .buttonStyle(CardActionButtonStyle())
        .environment(\.cardActionFillsWidth, true)
        .accessibilityLabel(Text(verbatim: online
            ? "Mit Städten: \(example.name) mit \(example.placesText). \(Self.onlineMeaning)"
            : "Ohne Städte: \(example.name), \(example.when). Bleibt auf dem iPhone."))
        .accessibilityIdentifier(online ? "placesQuestion.online" : "placesQuestion.keep")
    }

    // MARK: After „Mit Städten“

    /// The towns of this trip first (a handful of look-ups, seconds), the others little by little; a way back while it
    /// looks (critique M5).
    @ViewBuilder
    private var searching: some View {
        PlacesDraftMap(example: example, online: true)
            .aspectRatio(16 / 10, contentMode: .fit)
        HStack(spacing: Theme.Spacing.s) {
            ProgressView()
            Text(verbatim: "Erst für diese Reise, dann nach und nach für alle anderen.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        Button {} label: {
            Text(verbatim: "Doch ohne Städte")
        }
        .font(.subheadline)
        .accessibilityIdentifier("placesQuestion.back")
    }

    /// The trip's towns at its places, and its film: the moment to show; the card goes at the next opening.
    @ViewBuilder
    private var found: some View {
        PlacesDraftMap(example: example, online: true, named: true)
            .aspectRatio(16 / 10, contentMode: .fit)
        Text(verbatim: "Deine anderen Reisen bekommen ihre Städte nach und nach.")
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
        Button {} label: {
            Label {
                Text(verbatim: "Film ansehen")
            } icon: {
                Image(systemName: "play.fill")
            }
        }
        .buttonStyle(CardActionButtonStyle())
        .environment(\.cardActionFillsWidth, true)
        .accessibilityIdentifier("placesQuestion.film")
    }
}

/// The trip on the small map from the offline map: on the left its region filled as the atlas fills a visited country,
/// on the right its places as points joined in the trip's order, with their towns once they are known; the cover photo
/// small in the corner away from the places.
private struct PlacesDraftMap: View {
    let example: PlacesQuestionDraft.Example
    let online: Bool
    var named = false

    var body: some View {
        Canvas { context, size in
            draw(in: &context, size: size)
        }
        .overlay(alignment: example.coverCorner) {
            if let cover = example.cover {
                let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
                Image(uiImage: cover)
                    .resizable()
                    .accessibilityIgnoresInvertColors()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(PlaceLocatorStyle.ground, lineWidth: 2))
                    .padding(6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile + 4, style: .continuous))
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        // The window is square: the picture shows its middle, as wide as the picture.
        let side = Double(size.width)
        let shift = (Double(size.height) - side) / 2
        let window = example.window
        func shape(_ rings: [[GeoCoordinate]]) -> Path {
            var path = Path()
            for ring in rings {
                for piece in window.pieces(ring, side: side) {
                    guard let first = piece.first else { continue }
                    path.move(to: CGPoint(x: first.x, y: first.y + shift))
                    for point in piece.dropFirst() { path.addLine(to: CGPoint(x: point.x, y: point.y + shift)) }
                    path.closeSubpath()
                }
            }
            return path
        }
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(PlaceLocatorStyle.water))
        var borders = Path()
        for country in example.outlines {
            let land = shape(country.rings)
            guard !land.isEmpty else { continue }
            context.fill(land, with: .color(PlaceLocatorStyle.land), style: FillStyle(eoFill: true))
            borders.addPath(land)
        }
        context.stroke(borders, with: .color(PlaceLocatorStyle.ground), lineWidth: 0.75)
        guard online else {
            let region = shape(example.regionRings)
            context.fill(region, with: .color(Theme.accent.opacity(0.8)), style: FillStyle(eoFill: true))
            context.stroke(region, with: .color(Theme.accent), lineWidth: 1.5)
            return
        }
        let points = example.shownPlaces.map { place -> CGPoint in
            let point = window.point(place, side: side)
            return CGPoint(x: point.x, y: point.y + shift)
        }
        // The route and the points' rings in the text's colour: strong on the grey land in light and dark (WCAG 1.4.11).
        let ink = Color(uiColor: .label)
        var route = Path()
        if let first = points.first {
            route.move(to: first)
            for point in points.dropFirst() { route.addLine(to: point) }
        }
        context.stroke(route, with: .color(ink.opacity(0.7)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        let radius: CGFloat = points.count > 6 ? 4 : 5.5
        for point in points {
            let dot = CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius)
            context.fill(Path(ellipseIn: dot.insetBy(dx: -2, dy: -2)), with: .color(ink))
            context.fill(Path(ellipseIn: dot), with: .color(Theme.accent))
        }
        guard named else { return }
        for (point, town) in zip(points, example.towns) {
            let text = context.resolve(Text(verbatim: town).font(.caption.weight(.semibold)).foregroundStyle(ink))
            let measured = text.measure(in: size)
            let leftOfPoint = point.x > size.width * 0.62
            let x = leftOfPoint ? point.x - 9 - measured.width : point.x + 9
            let plate = CGRect(x: x - 4, y: point.y - measured.height / 2 - 2, width: measured.width + 8, height: measured.height + 4)
            context.fill(Path(roundedRect: plate, cornerRadius: 5), with: .color(PlaceLocatorStyle.ground.opacity(0.9)))
            context.draw(text, at: CGPoint(x: x, y: point.y), anchor: .leading)
        }
    }
}
