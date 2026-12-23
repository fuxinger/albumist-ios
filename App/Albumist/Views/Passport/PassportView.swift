import SwiftUI
import AlbumistCore
import AlbumistMap

/// „Reisepass“ (draft 3, „So bauen“, Fuchs 22.12.2026, E30-109): the travel atlas as a passport to turn the pages of. It opens
/// from „Deine Welt“, from a trip's stamp, there at the page of `country`, and from the map's „Alle Länder als Liste“, with that list.
struct PassportView: View {
    @Environment(AppModel.self) private var model
    var country: String?
    var listsCountries = false
    var zoom: Namespace.ID?
    static let zoomSource = "passport"

    var body: some View {
        if let zoom {
            content.navigationTransition(.zoom(sourceID: Self.zoomSource, in: zoom))
        } else {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        let passport = Passport(count: model.travelCount)
        if passport.isEmpty {
            ContentUnavailableView("Noch keine Reise", systemImage: "book.closed",
                                   description: Text("Dein Reisepass füllt sich mit deiner ersten Reise."))
                .navigationTitle("Reisepass")
                .navigationBarTitleDisplayMode(.inline)
        } else {
            PassportScreen(passport: passport, opensAt: listsCountries ? .overview : country.map(Passport.Page.country),
                           lists: listsCountries ? .countries : nil)
        }
    }
}

/// Where the passport was left, until Albumist quits: the cover opens by itself once, afterwards the book lies open where it was.
@MainActor
enum PassportVisit {
    static var wasOpened = false
    static var lastPage: Passport.Page?
}

/// A list or a question over the passport.
enum PassportSheet: Identifiable, Equatable {
    case countries, continents, places, trips, home, transfers, transfer(String), share

    /// The list a tap asks for; nil: the tap leads to a page or out of the passport.
    init?(_ action: PassportAction) {
        switch action {
        case .countries: self = .countries
        case .continents: self = .continents
        case .places: self = .places
        case .trips: self = .trips
        case .home: self = .home
        case .transfers: self = .transfers
        case .transfer(let code): self = .transfer(code)
        case .country, .map, .world, .trip, .photos: return nil
        }
    }

    var id: String {
        switch self {
        case .countries: "countries"
        case .continents: "continents"
        case .places: "places"
        case .trips: "trips"
        case .home: "home"
        case .transfers: "transfers"
        case .transfer(let code): "transfer.\(code)"
        case .share: "share"
        }
    }
}

/// How far the page is scrolled. A plain reference: scrolling draws nothing again.
private final class PassportOffset { var y = 0.0 }

struct PassportScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var passport: Passport
    @State private var turner: PassportTurner
    /// The overview and the map show this year; nil: all.
    @State private var year: Int?
    /// „Welt“ or „Europa“ as tapped; nil: as the countries lie (`Passport.opensOnEurope`).
    @State private var europe: Bool?
    @State private var trail = PassportTrail()
    @State private var sheet: PassportSheet?
    @State private var film: FilmRequest?
    @State private var films = FilmStarter()
    @State private var geography = PassportGeography.shared
    @State private var scroll = ScrollPosition(edge: .top)
    /// The page is scrolled away: the bar names the country.
    @State private var isDown = false
    @State private var offset = PassportOffset()
    /// Where the page gone back to was scrolled.
    @State private var returnsTo: Double?
    @State private var width: CGFloat = CardShelfMetrics.lastShelfWidth
    /// Hints that go once they were followed.
    @AppStorage("passport.lightUsed") private var lightUsed = false
    @AppStorage("passport.stampTapped") private var stampTapped = false

    init(passport: Passport, opensAt asked: Passport.Page? = nil, lists: PassportSheet? = nil) {
        self.passport = passport
        _sheet = State(initialValue: lists)
        func position(_ page: Passport.Page?) -> Int? { page.flatMap { passport.pages.firstIndex(of: $0) }.map { $0 + 1 } }
        let start = position(asked) ?? position(PassportVisit.lastPage)
            ?? (PassportVisit.wasOpened || UIAccessibility.isReduceMotionEnabled ? 1 : 0)
        _turner = State(initialValue: PassportTurner(position: start, last: passport.pages.count))
    }

    private var pages: [Passport.Page] { passport.pages }
    private func page(at position: Int) -> Passport.Page { pages.indices.contains(position - 1) ? pages[position - 1] : .overview }
    /// The page whose things stand under the book.
    private var settled: Passport.Page { page(at: turner.settled) }
    private var showsEurope: Bool { europe ?? passport.opensOnEurope(year: year) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                book
                PassportPager(turner: turner, title: PassportWords.title(page(at: turner.position))) { trail.clear() }
                controls
                if typeSize.isAccessibilitySize {
                    PassportPageRows(page: settled, passport: passport, year: year, act: act)
                        .padding(.horizontal, Theme.Spacing.l)
                }
                more
            }
            .padding(.bottom, Theme.Spacing.xl)
        }
        .scrollPosition($scroll)
        .onScrollGeometryChange(for: Double.self) { ($0.contentOffset.y + $0.contentInsets.top).rounded() } action: { _, y in
            offset.y = y
            if (y > 330) != isDown { isDown = y > 330 }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background { desk }
        .navigationTitle(barTitle)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .accessibilityAction(.escape) { dismiss() } // the hidden back button had it
        .toolbarVisibility(.hidden, for: .tabBar)
        .toolbar { bar }
        .sheet(item: $sheet) { sheet in
            PassportSheetView(sheet: sheet, passport: passport, year: $year, page: settled, act: act)
                .sheetSize(PassportSheetView.size(of: sheet, in: passport))
        }
        .filmGate(films) { film = $0 }
        .fullScreenCover(item: $film) { request in
            StartFilm(request: request, again: { model.travel.film($0, home: model.homes) }, onClose: { film = nil })
        }
        .task(id: passport.countries.map(\.code)) {
            await geography.load(from: model.worldMap, countries: passport.countries.map(\.code))
        }
        .task(id: model.startTravelKey) { await model.travel.load(model, for: model.startTravelKey) }
        .task { await openCover() }
        .onChange(of: turner.settled) { landed() }
        .onChange(of: passport.pages) { old, new in follow(old, new) }
    }

    // MARK: The book

    /// The book as large as the iPhone allows: 0.96 on the small one, 1.09 on the largest.
    private var scale: CGFloat {
        let across = width > 0 ? width : 402
        return min(1.1, across < 402 ? 1 - (402 - across) / 675 : 1 + (across - 402) / 402)
    }

    private var book: some View {
        PassportBook(turner: turner, tapTurns: settled != .map, onTurn: { trail.clear() },
                     label: { position in Text("Seite \(position) von \(pages.count): \(PassportWords.title(page(at: position)))") },
                     cover: PassportCover(newest: passport.countries.last, since: passport.overview().sinceYear),
                     page: { position in
            PassportPageView(page: page(at: position), number: position, passport: passport, year: year, showsEurope: showsEurope,
                             isCovered: turner.settled == 0, showsLightHint: !lightUsed, onLight: { lightUsed = true }, act: act)
        })
        .scaleEffect(scale, anchor: .top)
        .frame(height: 504 * scale, alignment: .top)
        .offset(x: -2.5, y: 8)
        .frame(maxWidth: .infinity)
    }

    private var desk: some View {
        EllipticalGradient(colors: [PassportStyle.deskCentre, PassportStyle.deskEdge], center: UnitPoint(x: 0.5, y: 0.38), endRadiusFraction: 0.9)
            .ignoresSafeArea()
    }

    /// The first time the closed passport is seen, then it opens by itself.
    private func openCover() async {
        PassportVisit.wasOpened = true
        guard turner.position == 0 else { return }
        try? await Task.sleep(for: .milliseconds(520))
        turner.turn(to: 1)
    }

    // MARK: The bar

    private var barTitle: Text {
        if isDown, case .country(let code) = settled { return Text(verbatim: PassportStyle.countryName(code)) }
        // Beside "‹ Übersicht" there is no room for it (it was cut to "Reisepa…", Mac run 51079186577).
        return trail.last == nil ? Text("Reisepass") : Text(verbatim: "")
    }

    @ToolbarContentBuilder
    private var bar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { dismiss() } label: { Image(systemName: "xmark") }
                .accessibilityLabel(Text("Reisepass schließen"))
                .accessibilityIdentifier("passport.close")
        }
        if let last = trail.last {
            ToolbarSpacer(.fixed, placement: .topBarLeading)
            ToolbarItem(placement: .topBarLeading) {
                Button(action: goBack) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        // Further down the country's name stands in the middle.
                        if !isDown { Text(verbatim: PassportWords.title(last.page)).lineLimit(1) }
                    }
                    .font(.subheadline.weight(.medium))
                }
                .accessibilityLabel(Text("Zurück: \(PassportWords.title(last.page))"))
                .accessibilityIdentifier("passport.back")
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { sheet = .countries } label: { Image(systemName: "list.bullet") }
                .accessibilityLabel(Text("Alle Länder"))
                .accessibilityIdentifier("passport.countries")
            Button { sheet = .share } label: { Image(systemName: "square.and.arrow.up") }
                .accessibilityLabel(Text("Teilen"))
                .disabled(passport.countries.isEmpty)
                .accessibilityIdentifier("passport.share")
        }
    }

    // MARK: Under the book

    @ViewBuilder
    private var controls: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            switch settled {
            case .overview where !passport.countries.isEmpty && turner.settled > 0:
                yearMenu
            case .map:
                if hasEurope {
                    Picker("Kartenausschnitt", selection: Binding(get: { showsEurope }, set: { europe = $0 })) {
                        Text("Welt").tag(false)
                        Text("Europa").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 190)
                }
                yearMenu
            case .stamps where !stampTapped && !passport.countries.isEmpty && !typeSize.isAccessibilitySize:
                Text("Tippe auf einen Stempel, dann öffnet sich die Seite des Landes.")
                    .font(.subheadline).foregroundStyle(PassportStyle.deskNote).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            default:
                EmptyView()
            }
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, 4)
    }

    /// Countries in Europe besides others: only then there is a nearer view.
    private var hasEurope: Bool {
        geography.world?.map.europe(visited: passport.countries(year: year).map(\.code), home: passport.homeCountry) != nil
    }

    /// The year of the overview, the map and the list of countries: „Mein Reisejahr“. Its look lies on its label, as in `EarthTools.year`.
    private var yearMenu: some View {
        Menu {
            Picker("Jahr", selection: Binding(get: { year }, set: { (year, europe) = ($0, nil) })) {
                Text("Alle Jahre").tag(Int?.none)
                ForEach(passport.years, id: \.self) { Text(verbatim: String($0)).tag(Int?.some($0)) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 8) {
                year.map { Text(verbatim: String($0)) } ?? Text("Alle Jahre")
                Image(systemName: "chevron.down").imageScale(.small)
            }
            .fontWeight(.medium)
            .foregroundStyle(PassportStyle.petrol)
            .padding(.horizontal, 20)
            .frame(minHeight: Theme.buttonHeight)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .accessibilityLabel(Text("Jahr"))
        .accessibilityValue(year.map { Text(verbatim: String($0)) } ?? Text("Alle Jahre"))
        .accessibilityIdentifier("passport.year")
    }

    /// A country's trips and photos; without a country abroad the trips at home.
    @ViewBuilder
    private var more: some View {
        if case .country(let code) = settled, let country = passport.country(code) {
            PassportCountrySection(country: country, passport: passport, travel: model.travel, act: act, onPlay: play)
                .id(code)
                .transition(.opacity)
        } else if passport.countries.isEmpty, turner.settled == 1 {
            PassportTripsSection(title: Text("Deine Reisen"),
                                 trips: PassportTrip.make(passport.trips(), model: model), travel: model.travel,
                                 onOpen: { act(.trip($0)) }, onPlay: play)
        }
    }

    // MARK: Actions

    private func act(_ action: PassportAction) {
        switch action {
        case .country(let code):
            if case .stamps = settled { stampTapped = true }
            jump(to: .country(code))
        case .map: jump(to: .map)
        case .world: europe = false
        case .countries, .continents, .places, .trips, .home, .transfers, .transfer: sheet = PassportSheet(action)
        case .photos(let country, let place):
            sheet = nil
            Navigator.push(place.map { .passportPlace(country: country, place: $0) } ?? .country(code: country), on: navigator)
        case .trip(let id):
            // A trip put aside ("Nicht jetzt") counts but has no page: the list of trips shows it.
            guard let proposal = model.proposals.first(where: { $0.id == id }) else { return sheet = .trips }
            sheet = nil
            Navigator.push(.proposal(ProposalRef(proposal)), on: navigator)
        }
    }

    private func jump(to page: Passport.Page) {
        sheet = nil
        guard let place = pages.firstIndex(of: page).map({ $0 + 1 }), place != turner.position else { return }
        if turner.position > 0 { trail.leave(self.page(at: turner.position), offset: offset.y) }
        turner.turn(to: place)
    }

    private func goBack() {
        guard let stop = trail.back(), let index = pages.firstIndex(of: stop.page) else { return }
        returnsTo = stop.offset
        turner.turn(to: index + 1)
    }

    /// A page lies open: the book remembers it, what stands under it is new, and VoiceOver says where one is.
    private func landed() {
        guard turner.settled > 0 else { return }
        PassportVisit.lastPage = settled
        if let returnsTo { scroll.scrollTo(y: returnsTo) } else if offset.y > 1 { withAnimation(reduceMotion ? nil : .snappy) { scroll.scrollTo(edge: .top) } }
        returnsTo = nil
        UIAccessibility.post(notification: .pageScrolled,
                             argument: String(localized: "Seite \(turner.settled) von \(pages.count): \(PassportWords.title(settled))"))
    }

    /// The pages changed (a new country, a change of planes counted): the book stays at the page it lay open at.
    private func follow(_ old: [Passport.Page], _ new: [Passport.Page]) {
        trail.keep(new)
        let open = old.indices.contains(turner.position - 1) ? old[turner.position - 1] : .overview
        turner.place(at: (new.firstIndex(of: passport.nearest(to: open)) ?? 0) + 1, last: new.count)
        if let chosen = year, !passport.years.contains(chosen) { year = nil }
    }

    private func play(_ id: AlbumistID) {
        films.start({ await model.travel.film(id, in: model) }, purchases: purchases, play: { film = $0 })
    }
}
