import SwiftUI
import AlbumistCore
import AlbumistMap

/// "Deine Welt" under the trips: the globe (E30-111) and the passport side by side (draft 3 of E30-109), one count for both. The globe
/// leads to Apple's map and goes with "Orte online genauer bestimmen" (docs/PRIVACY.md); with it off the passport, whose map is on
/// the iPhone, stands there alone. Before the first trip a calm line says what will come here; trips in the home country alone are
/// trips too, with their places and no country (P4-R4; second check 22.12.2026, M11).
struct StartWorldTile: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Namespace private var zoom
    @State private var moment = PassportMomentStore.shared

    /// Where the start page scrolls to while a new country is stamped (`PassportMomentGate`).
    static let place = "startPage.world"

    var body: some View {
        let passport = Passport(count: model.travelCount)
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            StartSectionHeader(title: Text("Deine Welt"))
            if passport.isEmpty {
                Label {
                    Text("Die Karte füllt sich mit deiner ersten Reise.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "globe")
                }
                .font(.subheadline)
                .foregroundStyle(.noteText)
                .padding(Theme.Spacing.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("startPage.world.empty")
            } else {
                tiles(passport)
            }
        }
    }

    private func tiles(_ passport: Passport) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.Spacing.m))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Spacing.m))
        let all = passport.overview(), countries = moment.countBefore ?? passport.countries.count
        return layout {
            if model.settings.privacy.allowOnlineGeocoding {
                WorldTile(title: Text("Weltkugel"), hint: Text("Öffnet die Weltkugel"),
                          numbers: [String(localized: "\(all.tripCount) Reisen"),
                                    all.townCount > 0 ? String(localized: "\(all.townCount) \(all.townCount.formatted()) Orte") : nil],
                          action: { Navigator.push(.world(WorldEntry(zoom: zoom)), on: navigator) }, picture: {
                    WorldTileGlobe(countries: passport.countries, home: passport.homeCountry)
                })
                .matchedTransitionSource(id: EarthScreen.zoomSource, in: zoom)
                .accessibilityIdentifier("startPage.map")
            }
            WorldTile(title: Text("Reisepass"), hint: Text("Öffnet den Reisepass"),
                      numbers: countries == 0 ? [String(localized: "Noch kein Stempel")]
                          : [String(localized: "\(countries) Länder"), all.sinceYear.map { String(localized: "seit \(String($0))") }],
                      action: { Navigator.push(.passport(PassportEntry(zoom: zoom)), on: navigator) }, picture: {
                PassportObject(newest: passport.countries.last, since: all.sinceYear)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { moment.tile = $0 }
                    // On its way: the moment's own book lands here.
                    .opacity(moment.countBefore == nil ? 1 : 0)
                    .padding(.top, 9)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(EllipticalGradient(colors: [PassportStyle.deskCentre, PassportStyle.deskEdge], center: UnitPoint(x: 0.3, y: 0.1),
                                                   endRadiusFraction: 1.1))
            })
            .matchedTransitionSource(id: PassportView.zoomSource, in: zoom)
            .accessibilityIdentifier("startPage.passport")
        }
    }
}

/// A picture, a name and one line of numbers.
private struct WorldTile<Picture: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    var title: Text
    var hint: Text
    var numbers: [String?]
    var action: () -> Void
    @ViewBuilder var picture: Picture

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous)
        let line = Counted.join(numbers.compactMap { $0 })
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                picture
                    .frame(height: 112)
                    .frame(maxWidth: .infinity)
                    .clipped()
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: Theme.Spacing.xs) {
                        title.font(.headline).foregroundStyle(Color.primary)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: line)
                        .font(.footnote).monospacedDigit()
                        .foregroundStyle(.noteText)
                        .contentTransition(.numericText())
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Theme.Spacing.s)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .padding(Theme.Spacing.m)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Both tiles as tall as the taller one, when one line of numbers needs two.
            .frame(maxHeight: typeSize.isAccessibilitySize ? nil : .infinity, alignment: .top)
            .background(Theme.card)
            .clipShape(shape)
            .contentShape(shape)
            .overlay {
                if contrast == .increased {
                    shape.strokeBorder(Color(uiColor: .separator), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(title), \(line)"))
        .accessibilityHint(hint)
        .accessibilityAddTraits(.isButton)
    }
}

/// The map's tile: the globe with the visited countries, the ways there from home and photos of the last three.
private struct WorldTileGlobe: View {
    var countries: [Passport.Country]
    var home: String?
    @State private var geography = PassportGeography.shared
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    private static let radius = 79.0
    /// Where the globe's middle stands on the tile.
    private static let middle = UnitPoint(x: 0.54, y: 0.67)
    private static let photo = 26.0
    private static let ocean = [PassportStyle.adaptive(0xE4EFF8, 0x18324A), PassportStyle.adaptive(0xB9D4EA, 0x0C1D2D)]
    private static let sky = [PassportStyle.adaptive(0xF4F8FC, 0x1B2633), PassportStyle.adaptive(0xDBE8F4, 0x0F1720)]
    private static let land = PassportStyle.adaptive(0xF8F5EF, 0x2F3B47)
    private static let visited = PassportStyle.adaptive(0xF0B98A, 0xB9784A)
    private static let border = PassportStyle.adaptive(0xFFFFFF, 0x10161C)
    private static let lines = PassportStyle.adaptive(0x5A7896, 0xA0BEDC)
    private static let way = PassportStyle.adaptive(0xFF9F4A, 0xFF9545)
    private static let rim = PassportStyle.adaptive(0xFFFFFF, 0xF4EFE8)
    private static let homeRing = PassportStyle.adaptive(0x1D1D1F, 0xF4EFE8)
    private static let homeFill = PassportStyle.adaptive(0xFFFFFF, 0x1D1D1F)

    private static let air = Gradient(stops: [.init(color: ocean[1].opacity(0), location: 0.88), .init(color: ocean[1].opacity(0.6), location: 0.92),
                                              .init(color: ocean[1].opacity(0), location: 1)])
    private static let shade = Gradient(stops: [.init(color: .black.opacity(0), location: 0.55), .init(color: .black.opacity(0.18), location: 1)])

    private var codes: [String] { countries.map(\.code) }
    private var key: String { PassportGeography.globeKey(codes, home: home, radius: Self.radius) }

    var body: some View {
        GeometryReader { space in
            let middle = CGPoint(x: space.size.width * Self.middle.x, y: space.size.height * Self.middle.y)
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in draw(context, at: middle) }
                if let globe = geography.globes[key] {
                    if let home = globe.home {
                        Circle().fill(Self.homeFill).stroke(Self.homeRing, lineWidth: 2)
                            .frame(width: 10, height: 10)
                            .position(x: middle.x + home.x, y: middle.y + home.y)
                    }
                    ForEach(photos(on: globe, size: space.size, middle: middle)) { country in
                        if let id = country.cover, let place = globe.places[country.code] {
                            AssetThumbnail(id: id, side: Self.photo).environment(\.thumbnailShowsVideoLength, false)
                                .frame(width: Self.photo, height: Self.photo)
                                .clipShape(Circle())
                                .overlay { Circle().stroke(Self.rim, lineWidth: 2) }
                                .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
                                .position(x: middle.x + place.x, y: middle.y + place.y)
                        }
                    }
                }
            }
        }
        .background(EllipticalGradient(colors: Self.sky, center: .top, endRadiusFraction: 1))
        .environment(\.layoutDirection, .leftToRight)
        .task(id: key) {
            await geography.load(from: model.worldMap, countries: codes)
            await geography.makeGlobe(over: codes, home: home, radius: Self.radius)
        }
        .accessibilityHidden(true)
    }

    /// The newest three with a photo whose places stand clear of each other, whole on the tile.
    private func photos(on globe: PassportGeography.Globe, size: CGSize, middle: CGPoint) -> [Passport.Country] {
        let points = countries.reversed().filter { $0.cover != nil }.compactMap { country in
            globe.places[country.code].map { (id: country.code, point: NaturalEarthProjection.Point(x: Double($0.x), y: Double($0.y))) }
        }
        let inside = CGRect(origin: CGPoint(x: -middle.x, y: -middle.y), size: size).insetBy(dx: Self.photo / 2 + 4, dy: Self.photo / 2 + 4)
        let chosen = PassportGlobe.apart(points, from: globe.home.map { .init(x: Double($0.x), y: Double($0.y)) }, by: Self.photo + 4, atMost: 3) {
            inside.contains(CGPoint(x: $0.x, y: $0.y))
        }
        return chosen.compactMap { code in countries.first { $0.code == code } }
    }

    private func draw(_ context: GraphicsContext, at middle: CGPoint) {
        var context = context
        context.translateBy(x: middle.x, y: middle.y)
        let radius = Self.radius, disc = Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        let air = radius * 1.09
        context.fill(Path(ellipseIn: CGRect(x: -air, y: -air, width: air * 2, height: air * 2)),
                     with: .radialGradient(Self.air, center: .zero, startRadius: 0, endRadius: air))
        context.fill(disc, with: .radialGradient(Gradient(colors: Self.ocean), center: CGPoint(x: -radius * 0.35, y: -radius * 0.45), startRadius: 0,
                                                 endRadius: radius * 1.45))
        guard let globe = geography.globes[key] else { return }
        context.clip(to: disc)
        context.stroke(globe.graticule, with: .color(Self.lines.opacity(0.16)), lineWidth: 0.5)
        for (land, color) in [(globe.land, Self.land), (globe.visited, Self.visited)] {
            context.fill(land, with: .color(color))
            context.stroke(land, with: .color(Self.border), lineWidth: 0.35)
        }
        context.fill(disc, with: .radialGradient(Self.shade, center: CGPoint(x: -radius * 0.25, y: -radius * 0.3), startRadius: 0, endRadius: radius * 1.25))
        let round = { (width: Double) in StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
        context.stroke(globe.ways, with: .color(Self.way.opacity(0.28)), style: round(3.4))
        context.stroke(globe.ways, with: .color(Self.way.opacity(scheme == .dark ? 0.9 : 0.85)), style: round(1.4))
    }
}
