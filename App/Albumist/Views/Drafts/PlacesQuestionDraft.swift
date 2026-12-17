import SwiftUI
import UIKit
import AlbumistCore
import AlbumistWorldMap

/// Draft of point 3 of the app review A159 (Fuchs 17.12.2026, E30-90, changes E30-20), third version after the blind
/// critiques of the first two (d2/kritik-p3.md, d2/kritik-p3-v2.md): Albumist starts without the question „Wie genau
/// sollen deine Orte sein?“, on the safe way (countries and regions, nothing leaves the iPhone). Once the home question
/// is answered, the question comes at the top of the start page, where „Dein Zuhause?“ was (one question at a time, seen
/// at the first glance): the newest trip twice on the small map drawn from the offline map (`LocatorWindow`, nothing
/// loads from the network). On the left as the iPhone names it alone, its region filled and named; on the right the
/// places of its photos joined as its route, empty name tags at the places that get one (their towns come from Apple's
/// map service, which is the question) and the film. Under both the same trip and what each side gives; in full width
/// what goes to Apple, in the app's own words („etwa einen pro Gegend“, Einstellungen › Datenschutz); only the two
/// buttons choose, the pictures are no buttons. After „Mit Städten“ the tags fill with the towns, first for this trip;
/// after „Ohne Städte“ or „Doch ohne Städte“ a short note says what stays and where it changes. German and English by
/// the view's locale (the words are the draft's, not yet in the catalog). Only for the draft's pictures
/// (`DraftA159Probe`): nothing in the app sets `PlacesQuestionDraft.shown`, so the start page never shows it.
///
/// Rules the draft shows for the build: the question stays at the top until it is answered; passed over at three
/// openings it moves under the trips as today's small note (`StartOfflineNote`), which shows only then and never after
/// an answer; a new install starts without cities (`PrivacySettings.allowOnlineGeocoding` off); the switch in the
/// settings takes the card's words („Städte, Karte und Film“); after „Doch ohne Städte“ the trips show their countries and
/// regions again.
@MainActor
enum PlacesQuestionDraft {
    /// The trip the card shows; set by the probe only.
    static var shown: Example?
    /// Where the card is.
    static var stage = Stage.question

    enum Stage {
        /// The question, until it is answered.
        case question
        /// After „Mit Städten“: the towns of this trip first; two of them found.
        case searching
        /// After „Mit Städten“ without a network: it starts once the iPhone is online.
        case waitingForNetwork
        /// The trip's towns found, and its film: the moment to show; the card goes at the next opening.
        case found
        /// After „Ohne Städte“: a short note in the card's place, gone at the next opening.
        case declined
        /// After „Doch ohne Städte“ while it looked: the same, saying that nothing more goes out.
        case stopped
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
        /// The places' towns, only for the pictures after „Mit Städten“.
        var towns: [String] = []
        /// The regions the places lie in, from the offline map (`prepare`).
        var regionRings: [[GeoCoordinate]] = []
        /// The countries as the travel atlas draws them (`prepare`).
        var outlines: [AtlasOutlines.Country] = []

        /// The row under both pictures: the same trip at the same time, whichever the answer (critique S2).
        var row: String { "\(name) · \(when)" }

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

        /// The places in a square of `side`, in the trip's order.
        func points(side: Double) -> [(x: Double, y: Double)] {
            shownPlaces.map { window.point($0, side: side) }
        }

        /// The corner for the small cover photo: away from where the places lie.
        var coverCorner: Alignment {
            let side = 100.0
            let spots = points(side: side)
            let x = spots.map { $0.x }.reduce(0, +) / Double(max(spots.count, 1))
            let y = spots.map { $0.y }.reduce(0, +) / Double(max(spots.count, 1))
            switch (x > side / 2, y > side / 2) {
            case (true, true): return .topLeading
            case (true, false): return .bottomLeading
            case (false, true): return .topTrailing
            case (false, false): return .bottomTrailing
            }
        }

        /// The corner for the film's badge: of the other three, the one farthest from the places.
        var badgeCorner: Alignment {
            let side = 100.0
            let spots = points(side: side)
            let corners: [(corner: Alignment, x: Double, y: Double)] = [
                (.topLeading, 0, 0), (.topTrailing, side, 0), (.bottomLeading, 0, side), (.bottomTrailing, side, side),
            ]
            func room(_ x: Double, _ y: Double) -> Double {
                spots.map { ($0.x - x) * ($0.x - x) + ($0.y - y) * ($0.y - y) }.min() ?? side * side
            }
            let free = corners.filter { $0.corner != coverCorner }
            return free.max { room($0.x, $0.y) < room($1.x, $1.y) }?.corner ?? .bottomLeading
        }
    }

    /// The countries and the regions of the places from the offline map, before the pictures are drawn; the name the
    /// iPhone gives the trip without towns: its region when all places lie in one, else its country, in the card's
    /// language. The offline map's own lookup, as the app's names without Apple's map service.
    static func prepare(_ example: Example, english: Bool = false) async -> Example {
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
            func named(_ region: OfflineWorldMap.Region?) -> String? {
                guard let region else { return nil }
                return english ? region.nameEN : region.nameDE
            }
            let name = regions.count == 1 ? named(regions.first) : named(matches.first?.country)
            return (name, rings)
        }.value
        if let name = known.name { example.name = name }
        example.regionRings = known.rings
        return example
    }
}

/// The card's place on the start page: at the top, under „Dein Zuhause?“ and only once that is answered (one question
/// at a time); after an answer its short note in the same place.
struct PlacesQuestionDraftSlot: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let example = PlacesQuestionDraft.shown, model.homeQuestionStep == nil {
            PlacesQuestionDraftCard(example: example, stage: PlacesQuestionDraft.stage)
        }
    }
}

/// The draft's words in German and English (critique M6); the catalog's in the build, with `PromiseWordingTests` for
/// the sentence on what goes to Apple.
struct PlacesQuestionWords {
    let english: Bool

    var title: String { english ? "How should your trips look?" : "Wie sollen deine Reisen aussehen?" }
    var searchingTitle: String { english ? "Finding cities" : "Städte werden gesucht" }
    var foundTitle: String { english ? "Your trip and its cities" : "Deine Reise mit ihren Städten" }
    var declinedTitle: String { english ? "Everything stays on your iPhone" : "Alles bleibt auf dem iPhone" }
    var stoppedTitle: String { english ? "Nothing more goes out" : "Ab jetzt geht nichts mehr hinaus" }
    var keep: String { english ? "Without Cities" : "Ohne Städte" }
    var online: String { english ? "With Cities" : "Mit Städten" }
    var keepGives: String { english ? "Countries and regions" : "Länder und Regionen" }
    var staysHere: String { english ? "Stays on your iPhone" : "Bleibt auf dem iPhone" }
    var onlineGives: String { english ? "Cities, map and trip movies" : "Städte, Karte und Film" }
    /// What goes to Apple with cities: every photo with a place, about one place per area, never a photo (critique S1;
    /// the settings' words, `SettingsView`).
    var price: String {
        english
            ? "With cities, Apple's map service learns where your photos were taken, roughly one place per area, never a photo."
            : "Mit Städten erfährt Apples Kartendienst die Orte deiner Fotos, etwa einen pro Gegend, nie ein Foto."
    }
    var learnMore: String { english ? "Learn More" : "Mehr erfahren" }
    /// Names the switch, which takes the card's words in the build (critique M3).
    var later: String {
        english
            ? "You can change this later in Settings › Privacy › Cities, Map and Trip Movies."
            : "Später änderbar: Einstellungen › Datenschutz › Städte, Karte und Film."
    }
    var searching: String {
        english
            ? "First for this trip, then little by little for all photos with a location."
            : "Erst für diese Reise, dann nach und nach für alle Fotos mit Ort."
    }
    var waiting: String {
        english
            ? "As soon as you're online: first for this trip, then little by little for all photos with a location."
            : "Sobald du online bist: erst für diese Reise, dann nach und nach für alle Fotos mit Ort."
    }
    var back: String { english ? "Without Cities After All" : "Doch ohne Städte" }
    var found: String {
        english ? "The other places of your photos follow little by little." : "Die übrigen Orte deiner Fotos folgen nach und nach."
    }
    var film: String { english ? "Watch Movie" : "Film ansehen" }
    var filmBadge: String { english ? "Movie" : "Film" }
    var declined: String {
        english
            ? "You can turn on cities, map and trip movies any time in Settings › Privacy."
            : "Städte, Karte und Film kannst du jederzeit unter Einstellungen › Datenschutz einschalten."
    }
    var stopped: String { english ? "Your trips show countries and regions again." : "Deine Reisen zeigen wieder Länder und Regionen." }
}

/// „Wie sollen deine Reisen aussehen?“: the same trip twice, what each side gives, what goes to Apple, two buttons.
struct PlacesQuestionDraftCard: View {
    let example: PlacesQuestionDraft.Example
    let stage: PlacesQuestionDraft.Stage
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale

    private var words: PlacesQuestionWords { PlacesQuestionWords(english: locale.identifier.hasPrefix("en")) }

    var body: some View {
        Card {
            Label {
                Text(verbatim: title)
            } icon: {
                IconTile(systemName: symbol, tint: Theme.accent)
            }
            .font(.headline)
            .labelStyle(WholeWordsLabelStyle(alignment: .leading))
            .accessibilityAddTraits(.isHeader)
            switch stage {
            case .question:
                question
            case .searching, .waitingForNetwork:
                searching
            case .found:
                found
            case .declined, .stopped:
                note
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("placesQuestion.card")
    }

    private var title: String {
        switch stage {
        case .question: words.title
        case .searching, .waitingForNetwork: words.searchingTitle
        case .found: words.foundTitle
        case .declined: words.declinedTitle
        case .stopped: words.stoppedTitle
        }
    }

    private var symbol: String {
        switch stage {
        case .declined, .stopped: "lock.iphone"
        default: "map.fill"
        }
    }

    // MARK: The question

    /// Side by side up to the largest sizes below the accessibility ones; there each picture stands over its answer
    /// (critique K2), the trip named once.
    @ViewBuilder
    private var question: some View {
        if typeSize.isAccessibilitySize {
            Text(verbatim: example.row)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PlacesDraftMap(example: example, online: false, words: words)
                    .aspectRatio(16 / 10, contentMode: .fit)
                gives(online: false)
                choose(online: false)
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                PlacesDraftMap(example: example, online: true, words: words, badge: true)
                    .aspectRatio(16 / 10, contentMode: .fit)
                gives(online: true)
                price
                choose(online: true)
            }
        } else {
            HStack(alignment: .top, spacing: Theme.Spacing.m) {
                column(online: false)
                column(online: true)
            }
            .fixedSize(horizontal: false, vertical: true)
            price
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.m) {
                    choose(online: false)
                    choose(online: true)
                }
                VStack(spacing: Theme.Spacing.s) {
                    choose(online: false)
                    choose(online: true)
                }
            }
        }
        Text(verbatim: words.later)
            .font(.footnote)
            .foregroundStyle(.noteText)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// One side: its picture, the trip and what the side gives. Not a button: only the buttons choose (critique M1).
    private func column(online: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PlacesDraftMap(example: example, online: online, words: words, badge: online)
                .aspectRatio(1, contentMode: .fit)
            Text(verbatim: example.row)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            gives(online: online)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// What a side gives, each with its symbol: on the left countries and regions and that it stays on the iPhone, on
    /// the right cities, map and film (critique S2).
    @ViewBuilder
    private func gives(online: Bool) -> some View {
        if online {
            line(words.onlineGives, symbol: "building.2")
        } else {
            line(words.keepGives, symbol: "globe.europe.africa")
            line(words.staysHere, symbol: "lock.iphone")
        }
    }

    private func line(_ text: String, symbol: String) -> some View {
        Label {
            Text(verbatim: text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(.noteText)
        }
        .font(.footnote)
        .labelStyle(WholeWordsLabelStyle(alignment: .leading))
    }

    /// What goes to Apple, in full width before the buttons, with the whole text one tap away (as `LearnMore`, whose
    /// sheet has the settings' full text; critique S1).
    private var price: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: words.price)
                .font(.footnote)
                .foregroundStyle(.noteText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {} label: {
                Text(verbatim: words.learnMore)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("placesQuestion.learnMore")
        }
    }

    /// The side's button: its name as the label, the trip and what it gives as the hint (critique K1).
    private func choose(online: Bool) -> some View {
        Button {} label: {
            Text(verbatim: online ? words.online : words.keep)
        }
        .buttonStyle(CardActionButtonStyle())
        .environment(\.cardActionFillsWidth, true)
        .accessibilityHint(Text(verbatim: online
            ? "\(example.row). \(words.onlineGives). \(words.price)"
            : "\(example.row). \(words.keepGives). \(words.staysHere)."))
        .accessibilityIdentifier(online ? "placesQuestion.online" : "placesQuestion.keep")
    }

    // MARK: After the answer

    /// The towns of this trip first (a handful of look-ups, seconds), filling the tags one by one, the others little by
    /// little; without a network it waits. The way back is a full tap target (critique M5).
    @ViewBuilder
    private var searching: some View {
        let waiting = stage == .waitingForNetwork
        PlacesDraftMap(example: example, online: true, words: words, named: waiting ? 0 : 2)
            .aspectRatio(16 / 10, contentMode: .fit)
        HStack(spacing: Theme.Spacing.s) {
            if waiting {
                Image(systemName: "wifi.slash")
                    .foregroundStyle(.noteText)
            } else {
                ProgressView()
            }
            Text(verbatim: waiting ? words.waiting : words.searching)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        Button {} label: {
            Text(verbatim: words.back)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("placesQuestion.back")
    }

    /// The trip's towns at its places, and its film: the moment to show; the card goes at the next opening.
    @ViewBuilder
    private var found: some View {
        PlacesDraftMap(example: example, online: true, words: words, named: Int.max)
            .aspectRatio(16 / 10, contentMode: .fit)
        Text(verbatim: words.found)
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
        Button {} label: {
            Label {
                Text(verbatim: words.film)
            } icon: {
                Image(systemName: "play.fill")
            }
        }
        .buttonStyle(CardActionButtonStyle())
        .environment(\.cardActionFillsWidth, true)
        .accessibilityIdentifier("placesQuestion.film")
    }

    /// After „Ohne Städte“ or „Doch ohne Städte“: what stays and where it changes (critique M4); gone at the next
    /// opening, and the small note under the trips stays away.
    private var note: some View {
        Text(verbatim: stage == .declined ? words.declined : words.stopped)
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("placesQuestion.note")
    }
}

/// The trip on the small map from the offline map: on the left its region filled as the atlas fills a visited country,
/// with the name the iPhone gives it; on the right its places as points joined in the trip's order, with name tags at
/// up to five of them, empty until their towns are known, and the film's badge; the cover photo small in the corner
/// away from the places. A picture: hidden for VoiceOver (the rows under it say the same), its words at most at the
/// largest size below the accessibility ones.
private struct PlacesDraftMap: View {
    let example: PlacesQuestionDraft.Example
    let online: Bool
    let words: PlacesQuestionWords
    /// How many tags show their town, in the order they are placed (the others stay empty).
    var named = 0
    var badge = false
    @Environment(\.colorScheme) private var scheme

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
        .overlay(alignment: example.badgeCorner) {
            if badge {
                Label {
                    Text(verbatim: words.filmBadge)
                } icon: {
                    Image(systemName: "film")
                }
                .font(.caption2.weight(.semibold))
                .labelStyle(.titleAndIcon)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(PlaceLocatorStyle.ground.opacity(0.92), in: Capsule())
                .padding(6)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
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
        let points = example.points(side: side).map { CGPoint(x: $0.x, y: $0.y + shift) }
        // Words, rings and the route in the text's colour: strong on the grey land in light and dark (WCAG 1.4.11).
        let ink = Color(uiColor: .label)
        guard online else {
            // In dark the filled region is the brightest area: less of it, so both sides weigh the same (critique K5).
            let region = shape(example.regionRings)
            context.fill(region, with: .color(Theme.accent.opacity(scheme == .dark ? 0.5 : 0.8)), style: FillStyle(eoFill: true))
            context.stroke(region, with: .color(Theme.accent), lineWidth: 1.5)
            regionName(in: &context, size: size, points: points, ink: ink)
            return
        }
        var route = Path()
        if let first = points.first {
            route.move(to: first)
            for point in points.dropFirst() { route.addLine(to: point) }
        }
        context.stroke(route, with: .color(ink.opacity(0.7)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        let radius: CGFloat = points.count > 6 ? 4 : 5.5
        var dots: [CGRect] = []
        for point in points {
            let dot = CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius)
            context.fill(Path(ellipseIn: dot.insetBy(dx: -2, dy: -2)), with: .color(ink))
            context.fill(Path(ellipseIn: dot), with: .color(Theme.accent))
            dots.append(dot.insetBy(dx: -2, dy: -2))
        }
        tags(in: &context, size: size, points: points, dots: dots, ink: ink)
    }

    /// The name the trip has without towns, on its region.
    private func regionName(in context: inout GraphicsContext, size: CGSize, points: [CGPoint], ink: Color) {
        guard !points.isEmpty else { return }
        let x = points.map(\.x).reduce(0, +) / CGFloat(points.count)
        let y = points.map(\.y).reduce(0, +) / CGFloat(points.count)
        let text = context.resolve(Text(verbatim: example.name).font(.caption.weight(.semibold)).foregroundStyle(ink))
        let measured = text.measure(in: size)
        let width = measured.width + 10, height = measured.height + 4
        let plate = CGRect(x: min(max(x - width / 2, 4), size.width - width - 4),
                           y: min(max(y - height / 2, 4), size.height - height - 4), width: width, height: height)
        context.fill(Path(roundedRect: plate, cornerRadius: 5), with: .color(PlaceLocatorStyle.ground.opacity(0.92)))
        context.draw(text, at: CGPoint(x: plate.minX + 5, y: plate.midY), anchor: .leading)
    }

    /// The name tags: the first and the last place, then the ones farthest from those tagged, at most five; each beside
    /// its point where there is room, off the other tags and points and, where it can, off the route (critique K4).
    /// Empty tags look like text still loading; `named` of them show their town.
    private func tags(in context: inout GraphicsContext, size: CGSize, points: [CGPoint], dots: [CGRect], ink: Color) {
        let sample = context.resolve(Text(verbatim: "Ag").font(.caption.weight(.semibold)))
        let height = sample.measure(in: size).height + 4
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 3, dy: 3)
        var route: [CGPoint] = []
        for (from, to) in zip(points, points.dropFirst()) {
            let steps = max(1, Int(hypot(to.x - from.x, to.y - from.y) / 3))
            for step in 0...steps {
                let share = CGFloat(step) / CGFloat(steps)
                route.append(CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share))
            }
        }
        var placed: [CGRect] = []
        let emptyWidths: [CGFloat] = [30, 42, 26, 36, 22]
        for (rank, index) in Self.tagOrder(points).enumerated() {
            let point = points[index]
            let shows = rank < named && index < example.towns.count
            let text = shows ? context.resolve(Text(verbatim: example.towns[index]).font(.caption.weight(.semibold)).foregroundStyle(ink)) : nil
            let width = (text.map { $0.measure(in: size).width } ?? emptyWidths[rank % emptyWidths.count]) + 10
            let gap: CGFloat = 8
            let candidates = [
                CGRect(x: point.x + gap, y: point.y - height / 2, width: width, height: height),
                CGRect(x: point.x - gap - width, y: point.y - height / 2, width: width, height: height),
                CGRect(x: point.x - width / 2, y: point.y - gap - height, width: width, height: height),
                CGRect(x: point.x - width / 2, y: point.y + gap, width: width, height: height),
            ].filter { plate in
                bounds.contains(plate) && !placed.contains { $0.insetBy(dx: -2, dy: -2).intersects(plate) }
                    && !dots.contains { $0.intersects(plate) }
            }
            func crossings(_ plate: CGRect) -> Int { route.filter { plate.contains($0) }.count }
            guard let plate = candidates.min(by: { crossings($0) < crossings($1) }) else { continue }
            placed.append(plate)
            context.fill(Path(roundedRect: plate, cornerRadius: 5), with: .color(PlaceLocatorStyle.ground.opacity(0.92)))
            if let text {
                context.draw(text, at: CGPoint(x: plate.minX + 5, y: plate.midY), anchor: .leading)
            } else {
                let bar = CGRect(x: plate.minX + 5, y: plate.midY - 3.5, width: plate.width - 10, height: 7)
                context.fill(Path(roundedRect: bar, cornerRadius: 3.5), with: .color(Color(uiColor: .systemGray3)))
            }
        }
    }

    /// The order of the tags: first and last place, then each time the place farthest from those already chosen; at
    /// most five.
    static func tagOrder(_ points: [CGPoint], most: Int = 5) -> [Int] {
        guard points.count > 2 else { return Array(points.indices) }
        var chosen = [0, points.count - 1]
        while chosen.count < min(most, points.count) {
            func room(_ index: Int) -> CGFloat {
                chosen.map { hypot(points[$0].x - points[index].x, points[$0].y - points[index].y) }.min() ?? 0
            }
            guard let next = points.indices.filter({ !chosen.contains($0) }).max(by: { room($0) < room($1) }) else { break }
            chosen.append(next)
        }
        return chosen
    }
}
