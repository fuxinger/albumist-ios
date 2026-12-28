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
    /// The start page's tile the passport is taken from and goes back into (A197, E30-145); nil: iOS' own way.
    var still: TileStill?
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
                           lists: listsCountries ? .countries : nil, still: still)
        }
    }
}

/// Where the passport was left, until Albumist quits: the cover opens by itself once, afterwards the book lies open where it was.
@MainActor
enum PassportVisit {
    static var wasOpened = false
    static var lastPage: Passport.Page?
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
    @State private var way: PassportWay
    /// It lies on the table again and is about to go (`Navigator.leave`).
    @State private var showsTabBar = false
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
    /// The country just counted on its pale stamp.
    @State private var pressed: String?
    /// Hints that go once they were followed.
    @AppStorage("passport.lightUsed") private var lightUsed = false
    @AppStorage("passport.stampTapped") private var stampTapped = false

    init(passport: Passport, opensAt asked: Passport.Page? = nil, lists: PassportSheet? = nil, still: TileStill? = nil) {
        self.passport = passport
        let way = PassportWay(still)
        _way = State(initialValue: way)
        _sheet = State(initialValue: lists)
        func position(_ page: Passport.Page?) -> Int? { page.flatMap { passport.pages.firstIndex(of: $0) }.map { $0 + 1 } }
        let start = position(asked) ?? position(PassportVisit.lastPage)
            ?? (PassportVisit.wasOpened || !way.isOpen || UIAccessibility.isReduceMotionEnabled ? 1 : 0)
        let turner = PassportTurner(position: start, last: passport.pages.count)
        // Taken from the table it is closed, and its cover turns over on the way.
        if !way.isOpen { turner.lid = 0 }
        _turner = State(initialValue: turner)
    }

    private var pages: [Passport.Page] { passport.pages }
    private func page(at position: Int) -> Passport.Page { pages.indices.contains(position - 1) ? pages[position - 1] : .overview }
    /// The page whose things stand under the book.
    private var settled: Passport.Page { page(at: turner.settled) }
    private var stamped: [String] { passport.countries.map(\.code) + passport.asked.map(\.code) } // pale ones too: their outlines
    private var showsEurope: Bool { europe ?? passport.opensOnEurope(year: year) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                book
                Group {
                    PassportPager(turner: turner, title: PassportWords.title(page(at: turner.position))) { trail.clear() }
                    controls
                    if typeSize.isAccessibilitySize {
                        PassportPageRows(page: settled, passport: passport, year: year, tripNames: tripNames, act: act)
                            .padding(.horizontal, Theme.Spacing.l)
                    }
                    more
                }
                .opacity(way.isOpen ? 1 : 0)
                .animation(.easeOut(duration: way.isOpen ? 0.25 : 0.12), value: way.isOpen)
            }
            .padding(.bottom, Theme.Spacing.xl)
        }
        .allowsHitTesting(way.isOpen && !way.isClosing)
        .scrollPosition($scroll)
        .onScrollGeometryChange(for: Double.self) { ($0.contentOffset.y + $0.contentInsets.top).rounded() } action: { _, y in
            offset.y = y
            if (y > 330) != isDown { isDown = y > 330 }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background { PassportDesk(way: way) }
        .navigationTitle(barTitle)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .accessibilityAction(.escape) { close() } // the hidden back button had it
        .toolbarVisibility(showsTabBar ? .automatic : .hidden, for: .tabBar)
        .toolbar { bar }
        .sheet(item: $sheet) { sheet in
            PassportSheetView(sheet: sheet, passport: passport, year: $year, page: settled, act: act)
                .sheetSize(PassportSheetView.size(of: sheet, in: passport))
        }
        .filmGate(films) { film = $0 }
        .fullScreenCover(item: $film) { request in
            StartFilm(request: request, again: { model.travel.film($0, home: model.homes) }, onClose: { film = nil })
        }
        .task(id: stamped) { await geography.load(from: model.worldMap, countries: stamped) }
        .sensoryFeedback(.impact(weight: .medium), trigger: pressed) { _, new in new != nil }
        .task(id: model.startTravelKey) { await model.travel.load(model, for: model.startTravelKey) }
        .task { await openCover() }
        .task { await way.watch(turner) }
        .onChange(of: turner.settled) { landed() }
        .onChange(of: passport.pages) { old, new in follow(old, new) }
        .onChange(of: passport.countries.map(\.code)) { showPressed() }
    }

    // MARK: The book

    /// The book as large as the iPhone allows: 0.96 on the small one, 1.09 on the largest.
    private static let bookOffset = CGSize(width: -2.5, height: 8)
    private var scale: CGFloat {
        let across = width > 0 ? width : 402
        return min(1.1, across < 402 ? 1 - (402 - across) / 675 : 1 + (across - 402) / 402)
    }

    /// The names of the trips the overview tells of (`PassportFact.make`).
    private var tripNames: [AlbumistID: String] {
        let shown = passport.overview(year: year), told = Set([shown.longestTrip?.id, shown.mostPhotographedTrip?.id].compactMap(\.self))
        return PassportTrip.names(passport.trips(year: year).filter { told.contains($0.id) }, model: model)
    }

    private var book: some View {
        let names = tripNames
        return PassportBook(turner: turner, tapTurns: settled != .map, onTurn: { trail.clear() },
                     label: { position in Text("Seite \(position) von \(pages.count): \(PassportWords.title(page(at: position)))") },
                     page: { position in
            PassportPageView(page: page(at: position), number: position, passport: passport, year: year, showsEurope: showsEurope,
                             isCovered: turner.settled == 0, showsLightHint: !lightUsed, onLight: { lightUsed = true }, tripNames: names,
                             act: act)
        })
        .scaleEffect(scale, anchor: .top)
        .frame(height: 504 * scale, alignment: .top)
        .offset(x: Self.bookOffset.width, y: Self.bookOffset.height)
        .frame(maxWidth: .infinity)
        .modifier(PassportFlight(way: way, turner: turner, cover: CGRect(
            x: Self.bookOffset.width - PassportStyle.page.width * scale / 2, y: Self.bookOffset.height + PassportBookShape.cover.minY * scale,
            width: PassportBookShape.cover.width * scale, height: PassportBookShape.cover.height * scale)))
    }

    /// The first time the closed passport is seen, then it opens by itself.
    private func openCover() async {
        PassportVisit.wasOpened = true
        guard turner.position == 0 else { return }
        try? await Task.sleep(for: .milliseconds(520))
        turner.turn(to: 1)
    }

    /// Back onto the table, while the start page still looks as it did; otherwise as iOS closes a page.
    private func close() {
        guard !way.isClosing else { return }
        guard let still = way.still, still.isCurrent, !reduceMotion, way.isOpen, turner.lifted == nil, turner.position > 0,
              let navigator else { return dismiss() }
        let mark = navigator.mark
        way.isClosing = true
        Task {
            if offset.y > 1 {
                withAnimation(.snappy(duration: 0.25)) { scroll.scrollTo(edge: .top) }
                try? await Task.sleep(for: .milliseconds(270))
            }
            // Something was opened over it meanwhile: it stays as it is.
            guard navigator.mark == mark else { return way.isClosing = false }
            await way.goBack(turner) {
                Task {
                    guard await !navigator.leave(ifStill: mark, showBar: { showsTabBar = true }) else { return }
                    showsTabBar = false
                    way.open(turner)
                }
            }
        }
    }

    // MARK: The bar

    private var barTitle: Text {
        if isDown, case .country(let code) = settled { return Text(verbatim: PassportStyle.countryName(code)) }
        // Beside "‹ Übersicht" there is no room for it (it was cut to "Reisepa…", Mac run 51079186577).
        return trail.last == nil ? Text("Reisepass") : Text(verbatim: "")
    }

    @ToolbarContentBuilder
    private var bar: some ToolbarContent {
        if way.isOpen {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: close) { Image(systemName: "xmark") }
                    .accessibilityLabel(Text("Reisepass schließen"))
                    .accessibilityIdentifier("passport.close")
            }
        }
        if !way.isOpen { ToolbarItem(placement: .principal) { TileOpeningBar() } }
        if way.isOpen, let last = trail.last {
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
        if way.isOpen {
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
    }

}

// MARK: Under the book and what a tap does

extension PassportScreen {
    @ViewBuilder
    private var controls: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            switch settled {
            case .overview where !passport.countries.isEmpty && turner.settled > 0:
                yearMenu()
            case .map:
                if hasEurope {
                    Picker("Kartenausschnitt", selection: Binding(get: { showsEurope }, set: { europe = $0 })) {
                        Text("Welt").tag(false)
                        Text("Europa").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 190)
                }
                yearMenu(isBeside: hasEurope && !typeSize.isAccessibilitySize)
            case .stamps(let index) where !passport.asked(on: index).isEmpty && !typeSize.isAccessibilitySize:
                PassportHint(text: Text("Blasser Stempel: Tippen zählt das Land mit. Halten zeigt die Fotos und „Nein“."))
            case .stamps where !stampTapped && !passport.countries.isEmpty && !typeSize.isAccessibilitySize:
                PassportHint(text: Text("Tippe auf einen Stempel, dann öffnet sich die Seite des Landes."))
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
    /// `isBeside`: next to „Welt, Europa“ it is as high as that; the finger has 44 points of height there too.
    private func yearMenu(isBeside: Bool = false) -> some View {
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
            .font(isBeside ? .subheadline : .body)
            .fontWeight(.medium)
            .foregroundStyle(PassportStyle.petrol)
            .padding(.horizontal, isBeside ? 16 : 20)
            .frame(minHeight: isBeside ? 32 : Theme.buttonHeight)
            .glassEffect(.regular.interactive(), in: .capsule)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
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
        case .countries, .continents, .places, .trips, .home, .transfers, .question: sheet = PassportSheet(action)
        case .answer(let code, let wasThere):
            pressed = wasThere == true ? code : nil
            model.answer(code, wasThere: wasThere)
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

    /// The stamp just pressed is seen: on another page of stamps the book turns there.
    private func showPressed() {
        guard let code = pressed, let index = passport.countries.firstIndex(where: { $0.code == code }) else { return }
        pressed = nil
        if case .stamps = settled { jump(to: .stamps(index / Passport.stampsPerPage)) }
    }

    private func play(_ id: AlbumistID) {
        films.start({ await model.travel.film(id, in: model) }, purchases: purchases, play: { film = $0 })
    }
}
