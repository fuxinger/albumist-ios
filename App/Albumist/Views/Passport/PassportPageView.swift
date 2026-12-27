import SwiftUI
import AlbumistCore
import AlbumistMap

/// What a tap on a page asks for; the screen decides (`PassportView`).
enum PassportAction: Equatable {
    case country(String), transfer(String), home
    /// All countries one only changed planes in.
    case transfers
    case map, countries, continents, places, trips
    /// The map from Europe back to the whole world.
    case world
    case trip(AlbumistID)
    /// All photos of a country, or of one place there.
    case photos(country: String, place: String?)
}

/// One page as it is printed: the same drawing in the book, on a shared picture and in the moment of a new country.
///
/// Everything has its place in points of the page (`PassportStyle.page`), and the book scales as a whole, so its words do not
/// follow the text size: they stand in the list under the book at the accessibility sizes (`PassportWords`), and VoiceOver reads
/// the page itself.
struct PassportPageView: View {
    var page: Passport.Page
    /// nil on a shared picture.
    var number: Int?
    var passport: Passport
    /// The overview and the map show one year.
    var year: Int?
    var showsEurope = false
    /// A picture to share: no home, no place names, no photo, nothing to tap.
    var isShared = false
    /// The cover still lies on it: the overview's number counts up once it has opened.
    var isCovered = false
    /// On the back of the opened cover, left of the spine.
    var isLeft = false
    /// The hint how to light the photo up, until it was done once.
    var showsLightHint = false
    var onLight: () -> Void = {}
    /// The names of the trips on the overview; a shared picture names none (`PassportFact.make`).
    var tripNames: [AlbumistID: String] = [:]
    var act: (PassportAction) -> Void = { _ in }

    var body: some View {
        content
            .frame(width: PassportStyle.page.width, height: PassportStyle.page.height, alignment: .topLeading)
            .background { PassportPaper(pattern: paper, mirrored: isLeft) }
            .overlay(alignment: .bottomTrailing) {
                if let number {
                    Text(verbatim: String(number)).font(.system(size: 11, weight: .semibold)).tracking(0.7).monospacedDigit()
                        .foregroundStyle(PassportStyle.note)
                        .padding(.trailing, 18).padding(.bottom, 13)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(PassportStyle.ink)
            .dynamicTypeSize(.large)
            .compositingGroup() // the stamps mix with this paper, not with what lies under the book
            .environment(\.layoutDirection, .leftToRight)
    }

    private var paper: PassportPaper.Pattern {
        switch page {
        case .overview: .rosette
        case .map, .stamps, .next: .waves
        case .country(let code): .country(PassportStamp(country: code).ink, number: passport.country(code)?.number ?? 1)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch page {
        case .overview:
            PassportOverviewPage(passport: passport, year: year, isShared: isShared, isCovered: isCovered, tripNames: tripNames, act: act)
        case .map:
            PassportMapPage(passport: passport, year: year, showsEurope: showsEurope, isShared: isShared, act: act)
        case .stamps(let index):
            PassportStampsPage(passport: passport, index: index, isShared: isShared, act: act)
        case .country(let code):
            if let country = passport.country(code) {
                PassportCountryPage(country: country, isShared: isShared, showsLightHint: showsLightHint, onLight: onLight)
            }
        case .next:
            PassportNextPage()
        }
    }
}

/// The line at the top of a page.
struct PassportPageHead: View {
    var title: Text
    var side: Text?

    var body: some View {
        HStack {
            title
            Spacer(minLength: 8)
            side
        }
        .font(.system(size: 11, weight: .semibold)).tracking(1.1).textCase(.uppercase).lineLimit(1)
        .foregroundStyle(PassportStyle.note)
        .padding(.leading, 24).padding(.trailing, 20)
        .frame(width: PassportStyle.page.width)
        .offset(y: 15)
    }
}

extension View {
    /// Its place on the page, from the top left.
    func onPage(x: CGFloat, y: CGFloat, width: CGFloat? = nil, height: CGFloat? = nil, alignment: Alignment = .topLeading) -> some View {
        frame(width: width, height: height, alignment: alignment).offset(x: x, y: y)
    }
}

// MARK: - Map

/// The world map with the numbers of the countries, and under it the newest ones as a list to tap.
private struct PassportMapPage: View {
    var passport: Passport
    var year: Int?
    var showsEurope: Bool
    var isShared: Bool
    var act: (PassportAction) -> Void
    /// Two columns of four rows of 44 points; with more countries the last cell opens the list of all.
    private static let cells = 8

    var body: some View {
        let countries = passport.countries(year: year), shown = passport.overview(year: year)
        let transfers = isShared || year != nil ? [] : passport.openTransfers, far = passport.countriesFarFromEurope(year: year)
        ZStack(alignment: .topLeading) {
            PassportPageHead(title: year.map { Text("Weltkarte \(String($0))") } ?? Text("Weltkarte"), side: Text("\(countries.count) Länder"))
            PassportMapView(countries: countries, transfers: transfers, home: isShared ? nil : passport.homeCountry, showsEurope: showsEurope,
                            onTap: isShared ? nil : { target in
                                switch target {
                                case .country(let code): act(.country(code))
                                case .home: act(.home)
                                case .transfer(let code): act(.transfer(code))
                                }
                            })
                            .offset(x: PassportGeography.box.minX, y: PassportGeography.box.minY)
            if !isShared, showsEurope, far > 0 { farther(far).onPage(x: 24, y: 174, height: 44) }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(countries.count.formatted()).font(PassportStyle.serif(30)).foregroundStyle(PassportStyle.petrol)
                Text(verbatim: line(countries, shown)).font(.system(size: 14)).foregroundStyle(PassportStyle.note)
                    .lineLimit(2).minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .combine)
            .onPage(x: 24, y: 214, width: 303)
            list(countries)
                .onPage(x: 24, y: 260, width: 301)
            if !isShared, year == nil { key(transfers).onPage(x: 24, y: 434, width: 285, height: 44, alignment: .leading) }
        }
    }

    /// The Europe view does not hide that there is more: how many countries lie farther away, and the way to them.
    private func farther(_ count: Int) -> some View {
        Button { act(.world) } label: {
            Text("+ \(count) weiter weg")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(PassportStyle.petrol)
                .padding(.horizontal, 11).frame(height: 28)
                .background(PassportStyle.paper, in: Capsule())
                .overlay { Capsule().strokeBorder(PassportStyle.petrol.opacity(0.35), lineWidth: 0.8) }
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Zeigt die ganze Welt"))
    }

    /// „von 195 Ländern · 3 von 7 Kontinenten“: the states alone are counted against the 195 (P4-R11).
    private func line(_ countries: [Passport.Country], _ shown: Passport.Overview) -> String {
        if let year {
            return countries.isEmpty ? String(localized: "\(String(year)): keine Reise ins Ausland") : String(localized: "im Jahr \(String(year))")
        }
        let states = shown.stateCount == countries.count ? String(localized: "von \(WorldStates.codes.count) Ländern")
            : String(localized: "davon \(shown.stateCount) der \(WorldStates.codes.count) Staaten")
        return states + " · " + String(localized: "\(shown.continents.count) von 7 Kontinenten")
    }

    private func list(_ countries: [Passport.Country]) -> some View {
        let newest = Array(countries.reversed()), fit = newest.count > Self.cells ? Self.cells - 1 : newest.count
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 0) {
            ForEach(newest.prefix(fit)) { country in
                cell(.country(country.code)) { entry(country) }
                    .accessibilityLabel(Text(verbatim: "\(country.number). \(PassportStyle.countryName(country.code)), \(country.firstDay.year)"))
                    .accessibilityHint(isShared ? Text(verbatim: "") : Text("Öffnet die Seite des Landes"))
            }
            if fit < newest.count {
                cell(.countries) {
                    Text("+ \(newest.count - fit) weitere").font(.system(size: 14.5, weight: .semibold)).foregroundStyle(PassportStyle.petrol)
                        .padding(.leading, 20)
                    Spacer(minLength: 0)
                }
                .accessibilityLabel(Text("Alle Länder"))
            }
        }
    }

    private func entry(_ country: Passport.Country) -> some View {
        let ink = PassportStyle.color(PassportStamp(country: country.code).ink)
        return HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(ink).frame(width: 9, height: 9)
            Text(verbatim: String(country.number)).fontWeight(.bold).foregroundStyle(ink).monospacedDigit()
            Text(verbatim: PassportStyle.shortCountryName(country.code)).lineLimit(2).minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: String(country.firstDay.year)).font(.system(size: 12)).foregroundStyle(PassportStyle.note).monospacedDigit()
            if !isShared { PassportChevron() }
        }
        .font(.system(size: 14.5))
    }

    @ViewBuilder
    private func cell(_ action: PassportAction, @ViewBuilder content: () -> some View) -> some View {
        let row = HStack(spacing: 0, content: content).frame(height: 44).contentShape(Rectangle())
        if isShared {
            row.accessibilityElement(children: .ignore)
        } else {
            Button { act(action) } label: { row }.buttonStyle(.plain)
        }
    }

    /// Home, and where one only changed planes.
    private func key(_ transfers: [String]) -> some View {
        HStack(spacing: 9) {
            if let home = passport.homeCountry {
                Button { act(.home) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "house.fill").font(.system(size: 10)).foregroundStyle(PassportStyle.petrol)
                        Text("Zuhause: \(PassportStyle.shortCountryName(home))")
                        PassportChevron()
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityHint(Text("Zeigt, wie dein Zuhause zählt"))
            }
            if let first = transfers.first {
                Button { act(transfers.count == 1 ? .transfer(first) : .transfers) } label: {
                    HStack(spacing: 4) {
                        Circle().strokeBorder(PassportStyle.line, style: StrokeStyle(lineWidth: 1.1, dash: [2, 1.6])).frame(width: 10, height: 10)
                        transfers.count == 1 ? Text("\(PassportStyle.shortCountryName(first)): Umstieg") : Text("\(transfers.count) Umstiege")
                        PassportChevron()
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityHint(Text("Nur umgestiegen, zählt nicht mit. Ändern"))
            }
        }
        .font(.system(size: 12.6, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
        .foregroundStyle(PassportStyle.petrol)
        .buttonStyle(.plain)
    }
}

struct PassportChevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).opacity(0.75).accessibilityHidden(true)
    }
}

// MARK: - Stamps

/// Up to eight stamps in two loose columns, a little crooked, and room for the next one.
private struct PassportStampsPage: View {
    var passport: Passport
    var index: Int
    var isShared: Bool
    var act: (PassportAction) -> Void

    @Environment(\.passportPrinting) private var printing

    var body: some View {
        let stamps = printing?.page ?? passport.stamps(on: index), count = printing?.count ?? passport.countries.count
        ZStack(alignment: .topLeading) {
            PassportPageHead(title: Text("Stempel"), side: stamps.isEmpty || isShared && printing == nil ? nil : Text("\(count) Stempel"))
            ForEach(Array(stamps.enumerated()), id: \.element.id) { place, country in
                let spot = PassportStamp(country: country.code).spot(place), scale = CGFloat(spot.scale)
                Group {
                    if isShared {
                        StampView(country: country, scale: scale).modifier(StampLanding(code: country.code))
                    } else {
                        Button { act(.country(country.code)) } label: { StampView(country: country, scale: scale).contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(PassportWords.stamp(country))
                            .accessibilityHint(Text("Öffnet die Seite des Landes"))
                    }
                }
                .position(x: spot.x, y: spot.y)
            }
            if stamps.count < Passport.stampsPerPage, !isShared {
                let spot = Self.next.spot(stamps.count)
                next.scaleEffect(spot.scale).position(x: spot.x, y: spot.y)
                if stamps.isEmpty, index == 0 {
                    Text("Deine erste Reise ins Ausland stempelt hier, mit Monat und Jahr.")
                        .font(.system(size: 15)).lineSpacing(3).multilineTextAlignment(.center).foregroundStyle(PassportStyle.note)
                        .onPage(x: 34, y: 232, width: 277, alignment: .top)
                }
            }
        }
    }

    /// The dashed ring has the round stamp's size.
    private static let next = PassportStamp(form: .circle, ink: .petrol, tilt: 0)

    private var next: some View {
        ZStack {
            Circle().strokeBorder(style: StrokeStyle(lineWidth: 1.6, dash: [5, 6])).frame(width: 116, height: 116)
            Text("DEIN NÄCHSTES", comment: "Empty stamp in the passport: your next one, two short words")
                .font(.system(size: 11.5, weight: .bold)).tracking(1.4).multilineTextAlignment(.center).frame(width: 88)
        }
        .foregroundStyle(PassportStyle.note)
        .rotationEffect(.degrees(-3))
        .accessibilityHidden(true)
    }
}

// MARK: - Country

/// A country's page: the user's photo engraved in its ink, the stamp across it, and what stands behind the number.
private struct PassportCountryPage: View {
    var country: Passport.Country
    var isShared: Bool
    var showsLightHint: Bool
    var onLight: () -> Void
    @State private var geography = PassportGeography.shared
    @Environment(\.passportPrinting) private var printing

    var body: some View {
        let stamp = PassportStamp(country: country.code), ink = PassportStyle.color(stamp.ink), size = stamp.size
        let turn = stamp.tilt + (stamp.tilt > 0 ? -3 : 3)
        // Over the picture's edge, and with its lower rim above the country's name, however long that is (A229: it lay on the "h" of
        // "Österreich").
        let x = min(256 - size.width / 2, 331 - size.width), y = 290 - (stamp.turned(by: turn).height + size.height) / 2
        ZStack(alignment: .topLeading) {
            PassportPageHead(title: Text("Dein \(PassportWords.ordinal(country.number)) Land"),
                             side: country.continent.map { Text(verbatim: PassportStyle.continentName($0)) })
                .offset(y: -4)
            if !isShared, !country.isStopover { watermark(ink).opacity(printing?.words ?? 1) }
            PassportPicture(country: country, showsOutline: isShared || country.isStopover,
                            stamp: CGRect(x: x - 20, y: y - 36, width: size.width, height: size.height), onLight: onLight)
                .offset(x: 20, y: 36)
            StampView(country: country)
                .modifier(StampLanding(code: country.code, isBig: true))
                .rotationEffect(.degrees(stamp.tilt > 0 ? -3 : 3))
                .offset(x: x, y: y)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: PassportStyle.countryName(country.code))
                    .font(PassportStyle.serif(34)).foregroundStyle(ink).lineLimit(2).minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                Text(country.isStopover ? "Zwischenstopp: \(month)" : "Erster Besuch: \(month)")
                    .font(.system(size: 15)).foregroundStyle(PassportStyle.note).padding(.top, 6)
                if !isShared {
                    Text(verbatim: PassportWords.facts(country)).font(.system(size: 15, weight: .semibold)).padding(.top, 9)
                    if country.towns.count > 1 {
                        Text(verbatim: PassportWords.towns(country)).font(.system(size: 15)).lineLimit(3).padding(.top, 2)
                            .foregroundStyle(PassportStyle.note).frame(maxWidth: 268, alignment: .leading)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .opacity(printing?.words ?? 1)
            .onPage(x: 24, y: 286, width: 299, height: 165)
            if showsLightHint, !isShared, !country.isStopover, country.cover != nil {
                PassportWords.lightHint.font(.system(size: 12.5)).foregroundStyle(PassportStyle.note)
                    .onPage(x: 24, y: 454, width: 280, alignment: .leading)
            }
        }
    }

    private var month: String { country.firstMonth.formatted(.dateTime.month(.wide).year()) }

    private func watermark(_ ink: Color) -> some View {
        Canvas { context, size in
            guard let outline = geography.outlines[country.code] else { return }
            let drawn = outline.applying(CGAffineTransform(scaleX: size.width, y: size.height))
            context.fill(drawn, with: .color(ink.opacity(0.085)), style: FillStyle(eoFill: true))
        }
        .frame(width: 176, height: 176)
        .offset(x: 183, y: 281)
        .accessibilityHidden(true)
    }
}

// MARK: - The last page

private struct PassportNextPage: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            PassportPageHead(title: Text("Noch frei"))
            VStack(spacing: 0) {
                ZStack {
                    Circle().strokeBorder(style: StrokeStyle(lineWidth: 1.8, dash: [6, 7])).frame(width: 136, height: 136)
                    Circle().strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [3.5, 6])).frame(width: 103, height: 103)
                }
                .foregroundStyle(PassportStyle.line.opacity(0.7))
                .accessibilityHidden(true)
                Text("Platz für dein nächstes Land").font(PassportStyle.serif(26)).padding(.top, 28).padding(.bottom, 10)
                Text("Kommst du aus einem neuen Land zurück, stempelt Albumist es hier ein, sobald die Fotos auf deinem iPhone sind.")
                    .font(.system(size: 15)).lineSpacing(3).foregroundStyle(PassportStyle.note)
            }
            .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)
            .onPage(x: 30, y: 92, width: 285, alignment: .top)
        }
    }
}
