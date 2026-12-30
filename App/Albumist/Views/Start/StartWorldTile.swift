import SwiftUI
import AlbumistCore
import AlbumistMap

/// "Deine Welt" under the trips: the globe (E30-111) and the passport (E30-109) on one table (A197, „Auf dem Tisch“, E30-145), with the
/// user's own photos on its prints and one count for both. The globe leads to Apple's map and goes with "Orte online genauer bestimmen"
/// (docs/PRIVACY.md); with it off the passport, whose map is on the iPhone, has the whole table. Before the first trip a calm line says what
/// will come here; trips in the home country alone are trips too, with their places and no country (P4-R4; second check 22.12.2026, M11).
struct StartWorldTile: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Namespace private var zoom
    @State private var moment = PassportMomentStore.shared
    @State private var places = Places()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    /// Where the start page scrolls to while a new country is stamped (`PassportMomentGate`).
    static let place = "startPage.world"

    /// Where the tiles' pictures are on the screen. A plain reference: scrolling draws nothing again.
    private final class Places {
        var globe = CGRect.zero
        var pass = CGRect.zero
        /// A tile was tapped and its page is about to come.
        var isOpening = false
    }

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
                .overlay { CardEdge(shape: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)) }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("startPage.world.empty")
            } else {
                tiles(passport)
            }
        }
    }

    private func tiles(_ passport: Passport) -> some View {
        let isLargest = typeSize.isAccessibilitySize, layout = isLargest ? AnyLayout(VStackLayout(spacing: Theme.Spacing.m))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Spacing.m))
        let all = passport.overview(), countries = moment.countBefore ?? passport.countries.count
        let hasGlobe = model.settings.privacy.allowOnlineGeocoding, isPassWide = isLargest || !hasGlobe
        let trips = Trips(model: model), photos = trips.photos(isLargest && hasGlobe ? 5 : 3), stamped = passport.countries.last
        // At the largest text the tiles stand under one another, each with photos of its own.
        let passPhotos = isLargest && hasGlobe ? Array(photos.dropFirst(2)) : photos
        return layout {
            if model.settings.privacy.allowOnlineGeocoding {
                WorldTile(title: Text("Weltkugel"), hint: Text("Öffnet die Weltkugel"),
                          // Without a trip there are only countries to ask about: no „0 Reisen“.
                          numbers: [all.tripCount > 0 ? String(localized: "\(all.tripCount) Reisen") : String(localized: "Noch keine Reise"),
                                    all.townCount > 0 ? String(localized: "\(all.townCount) \(all.townCount.formatted()) Orte") : nil],
                          latest: trips.newest.map { String(localized: "neueste Reise \($0)") },
                          action: {
                              // On its way to a new trip: it is there at once, and opens from there.
                              if TileGlobeStore.shared.turning != nil { TileGlobeStore.shared.arrive() }
                              open({ .world(WorldEntry(zoom: zoom, still: $0)) }, still: { globeStill(isWide: isLargest) })
                          }, picture: {
                    StartTable(drawing: .globe, isWide: isLargest, photos: photos) { scale in
                        StartGlobe(count: model.travelCount, isWide: isLargest, scale: scale, cover: { trips.photos(of: $0).first })
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { places.globe = $0 }
                })
                .matchedTransitionSource(id: EarthScreen.zoomSource, in: zoom)
                .accessibilityIdentifier("startPage.map")
            }
            WorldTile(title: Text("Reisepass"), hint: Text("Öffnet den Reisepass"),
                      numbers: countries == 0 ? [String(localized: "Noch kein Stempel")]
                          : [String(localized: "\(countries) Länder"), all.sinceYear.map { String(localized: "seit \(String($0))") }],
                      latest: moment.countBefore == nil
                          ? stamped.map { String(localized: "neuester Stempel \(PassportStyle.countryName($0.code))") } : nil,
                      action: {
                          open({ .passport(PassportEntry(zoom: zoom, still: $0)) }, still: {
                              moment.countBefore == nil ? TileStill(ofPassport: places.pass, isWide: isPassWide, photos: passPhotos) : nil
                          })
                      }, picture: {
                // On its way the passport is away: the moment's own book lands here, and the passport lies there at once.
                StartTable(drawing: moment.countBefore != nil ? .passGone : stamped == nil ? .passEmpty : .pass, isWide: isPassWide,
                           photos: passPhotos) { scale in
                    if let stamped, moment.countBefore == nil {
                        TableStamp(country: stamped, isWide: isPassWide, scale: scale)
                    }
                }
                .animation(nil, value: moment.countBefore)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                    places.pass = $0
                    moment.tile = PassportLanding(on: $0, wide: isPassWide)
                }
            })
            .matchedTransitionSource(id: PassportView.zoomSource, in: zoom)
            .accessibilityIdentifier("startPage.passport")
        }
    }

    private func globeStill(isWide: Bool) -> TileStill? {
        guard let shown = TileGlobeStore.shared.shown, shown.order.isDark == (scheme == .dark) else { return nil }
        return TileStill(of: places.globe, isWide: isWide, globe: shown.globe)
    }

    /// Opens a page out of its tile (`TileOpening`); with Reduce Motion, or when the tile stands half under a bar, as iOS opens one.
    private func open(_ screen: @escaping (TileStill?) -> AppScreen, still: @escaping () -> TileStill?) {
        guard !reduceMotion, let navigator else { return Navigator.push(screen(nil), on: navigator) }
        guard !places.isOpening else { return }
        places.isOpening = true
        Task {
            // Until the tile no longer looks pressed: what opens is a picture of it.
            try? await Task.sleep(for: .milliseconds(35))
            places.isOpening = false
            if let still = still() { navigator.still { $0.push(screen(still)) } } else { navigator.push(screen(nil)) }
        }
    }

    /// The trips as the start page shows them, newest first: the photos of their cards, never one the user took out, a document or one of a
    /// suggestion the user put aside (Z350).
    @MainActor
    private struct Trips {
        private let model: AppModel
        private let shown: [AlbumProposal]

        init(model: AppModel) {
            self.model = model
            let open = model.proposals.filter { $0.kind.area == .trips && model.decisions[$0.id] != .reject }
            let byID = Dictionary(open.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            shown = model.travelCount.trips.reversed().compactMap { byID[$0.id] }
        }

        /// A trip's photos, first the one its card shows.
        func photos(of trip: AlbumistID) -> [AssetID] { shown.first { $0.id == trip }.map { photos(of: $0) } ?? [] }

        private func photos(of trip: AlbumProposal) -> [AssetID] {
            let all = model.proposalCoverIDs(for: trip)
            guard let sharp = CoverLoader.choices.shown(of: all) else { return [] }
            return [sharp] + all.lazy.filter { $0 != sharp }.prefix(TileTable.mostPrints)
        }

        /// For the prints on the table (`TileTable.photos`).
        func photos(_ count: Int) -> [AssetID] {
            var trips: [[AssetID]] = []
            for trip in shown where trips.count < count {
                let photos = photos(of: trip)
                if !photos.isEmpty { trips.append(photos) }
            }
            return TileTable.photos(of: trips, count: count)
        }

        /// "Island, Juni 2026", for VoiceOver.
        var newest: String? {
            shown.first.map { trip in
                let words = model.tripWords(for: trip, card: model.proposalCard(for: trip))
                return Counted.join([words.name, words.when].filter { !$0.isEmpty }, separator: ", ")
            }
        }
    }
}

/// A picture, a name and one line of numbers, in the form of the trips' cards above (`StartTripCard`).
private struct WorldTile<Picture: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    var title: Text
    var hint: Text
    var numbers: [String?]
    /// What the picture shows, for VoiceOver: the newest trip or stamp.
    var latest: String?
    var action: () -> Void
    @ViewBuilder var picture: Picture

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.compactCard, style: .continuous), isStrong = contrast == .increased
        let parts = numbers.compactMap { $0 }, line = Counted.join(parts), said = [line, latest].compactMap { $0 }.joined(separator: ", ")
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                picture
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: Theme.Spacing.xs) {
                        title.font(.headline).foregroundStyle(Color.primary)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(isStrong ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                            .accessibilityHidden(true)
                    }
                    // „8 countries · since 2011“ has no room on an iPhone SE: the first number alone then, never two lines beside one.
                    ViewThatFits(in: .horizontal) {
                        numberLine(line).lineLimit(1)
                        if !typeSize.isAccessibilitySize, let first = parts.first { numberLine(first).lineLimit(1) }
                        numberLine(line).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 10)
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.bottom, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Both tiles as tall as the taller one, when one line of numbers needs two.
            .frame(maxHeight: typeSize.isAccessibilitySize ? nil : .infinity, alignment: .top)
            .background(Theme.card)
            .clipShape(shape)
            .contentShape(shape)
            .overlay {
                if isStrong {
                    shape.strokeBorder(Color.primary, lineWidth: 1.5)
                        .allowsHitTesting(false)
                } else {
                    CardEdge(shape: shape)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(title), \(said)"))
        .accessibilityHint(hint)
        .accessibilityAddTraits(.isButton)
    }

    private func numberLine(_ words: String) -> some View {
        Text(verbatim: words)
            .font(.footnote).monospacedDigit()
            .foregroundStyle(contrast == .increased ? Color.primary : Theme.noteText)
            .contentTransition(.numericText())
    }
}
