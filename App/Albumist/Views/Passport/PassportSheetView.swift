import SwiftUI
import AlbumistCore
import AlbumistMap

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

/// What opens over the passport: the things a number counted, home, a change of planes, and the picture to share. System lists;
/// the look of paper is for the book alone.
struct PassportSheetView: View {
    var sheet: PassportSheet
    var passport: Passport
    @Binding var year: Int?
    /// The page under the sheet, for the picture to share.
    var page: Passport.Page
    var act: (PassportAction) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationRoot {
            content
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                            .accessibilityLabel(Text("Schließen"))
                            .accessibilityIdentifier("passport.sheet.close")
                    }
                }
        }
    }

    /// A question and a list of a few rows open at half height, a long list and the picture to share as a page.
    static func size(of sheet: PassportSheet, in passport: Passport) -> SheetSize {
        switch sheet {
        case .transfer, .home: .short
        case .countries, .continents: passport.countries.count < 5 ? .short : .page
        case .transfers: passport.openTransfers.count < 5 ? .short : .page
        case .places, .trips, .share: .page
        }
    }

    @ViewBuilder
    private var content: some View {
        switch sheet {
        case .countries: PassportCountryList(passport: passport, year: $year, act: act)
        case .continents: PassportContinentList(passport: passport, act: act)
        case .places: PassportPlaceList(passport: passport, act: act)
        case .trips: PassportTripList(passport: passport, year: year, act: act)
        case .home: PassportHomeList(passport: passport, act: act)
        case .transfers: PassportTransferList(passport: passport, act: act)
        case .transfer(let code): PassportTransferQuestion(code: code, passport: passport, act: act)
        case .share: PassportShareView(passport: passport, page: page, year: year)
        }
    }
}

/// A row that asks the passport for something and looks like one that opens a page.
private struct PassportRow<Label: View>: View {
    var action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.m) {
                label.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
    }
}

/// A row's name with its number at the end, under it at the accessibility sizes.
private struct NamedNumber: View {
    var name: Text
    var number: Text

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.s) {
                name.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                number.monospacedDigit().foregroundStyle(.noteText)
            }
            VStack(alignment: .leading, spacing: 2) {
                name
                number.monospacedDigit().foregroundStyle(.noteText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Countries

/// „Alle Länder“, the newest first, each with its small stamp; the quick way to a country, also with VoiceOver.
private struct PassportCountryList: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var passport: Passport
    @Binding var year: Int?
    var act: (PassportAction) -> Void

    var body: some View {
        let countries = passport.countries(year: year), shown = passport.overview(year: year)
        List {
            Section {
                ForEach(countries.reversed()) { country in
                    // New by its trip's year, as the overview counts: over New Year the stamp can say the next one.
                    PassportRow { act(.country(country.code)) } label: { row(country, isNew: shown.newCountryCodes.contains(country.code)) }
                        .accessibilityIdentifier("passport.country")
                }
                if countries.isEmpty {
                    (year == nil ? Text("Sobald du im Ausland warst, steht das Land hier.") : Text("Keine Reise ins Ausland")).foregroundStyle(.noteText)
                }
            } header: {
                if !countries.isEmpty {
                    Text(verbatim: [String(localized: "\(countries.count) Länder"),
                                    String(localized: "\(shown.continents.count) Kontinente")].joined(separator: " · "))
                        .textCase(nil)
                }
            }
            Section {
                if year == nil {
                    if let home = passport.homeCountry {
                        PassportRow { act(.home) } label: {
                            HStack(spacing: Theme.Spacing.m) {
                                Image(systemName: "house.fill").foregroundStyle(Theme.accent).frame(minWidth: 52)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Zuhause: \(PassportStyle.countryName(home))")
                                    Text("zählt nicht mit").font(.subheadline).foregroundStyle(.noteText)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                        .accessibilityIdentifier("passport.home")
                    }
                } else {
                    Button("Alle Jahre zeigen") { withAnimation { year = nil } }
                }
            }
        }
        .onPageGround()
        .navigationTitle(year.map { Text("Länder \(String($0))") } ?? Text("Alle Länder"))
    }

    /// At the accessibility sizes the stamp stands over the name, so a long name keeps its words whole (P3-11).
    private func row(_ country: Passport.Country, isNew: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.m))
        return layout {
            // The stamp as on its page, on a piece of paper.
            StampView(country: country, scale: 0.34)
                .frame(width: 52, height: 48)
                .background(PassportStyle.paper, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Spacing.s) {
                    Text(verbatim: PassportStyle.countryName(country.code)).font(.headline)
                    if isNew {
                        Text("Neu").font(.caption.weight(.semibold)).foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, 8).padding(.vertical, 2).background(Theme.accent, in: Capsule())
                    }
                }
                Text(verbatim: when(country)).font(.subheadline).foregroundStyle(.noteText)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func when(_ country: Passport.Country) -> String {
        let month = country.firstMonth.formatted(.dateTime.month(.wide).year())
        if country.isStopover { return String(localized: "Zwischenstopp: \(month)") }
        if let year {
            let places = passport.trips(year: year).filter { country.tripIDs.contains($0.id) }.compactMap(\.mainPlace)
            if !places.isEmpty { return places.joined(separator: ", ") }
        }
        guard country.tripIDs.count > 1 else { return month }
        return [String(localized: "seit \(month)"), String(localized: "\(country.tripIDs.count) Reisen")].joined(separator: " · ")
    }
}

// MARK: - Continents, places, trips

private struct PassportContinentList: View {
    var passport: Passport
    var act: (PassportAction) -> Void

    var body: some View {
        let open = passport.openContinents().map(PassportStyle.continentName)
        List {
            ForEach(passport.continents()) { group in
                Section {
                    ForEach(group.countries) { country in
                        PassportRow { act(.country(country.code)) } label: {
                            NamedNumber(name: Text(verbatim: PassportStyle.countryName(country.code)),
                                        number: Text(verbatim: String(country.firstDay.year)))
                        }
                    }
                } header: {
                    Text(verbatim: "\(PassportStyle.continentName(group.continent)) · " + String(localized: "\(group.countries.count) Länder"))
                        .textCase(nil)
                }
            }
            if !open.isEmpty {
                Section { Text("Noch offen: \(open.formatted(.list(type: .and)))").foregroundStyle(.noteText) }
            }
        }
        .onPageGround()
        .navigationTitle("Kontinente")
    }
}

private struct PassportPlaceList: View {
    @Environment(AppModel.self) private var model
    var passport: Passport
    var act: (PassportAction) -> Void

    var body: some View {
        List {
            ForEach(passport.places(photos: model.townCounts)) { group in
                Section {
                    ForEach(group.places) { place in
                        PassportRow { act(.photos(country: group.country, place: place.name)) } label: {
                            HStack(spacing: Theme.Spacing.m) {
                                PassportThumbnail(id: place.cover, symbol: "mappin.and.ellipse")
                                NamedNumber(name: Text(verbatim: place.name),
                                            number: Text("\(place.photos) \(place.photos.formatted()) Fotos"))
                            }
                        }
                    }
                } header: {
                    let country = PassportStyle.countryName(group.country)
                    Text(verbatim: (group.isHome ? String(localized: "Zuhause: \(country)") : country) + " · "
                        + String(localized: "\(group.places.count) \(group.places.count.formatted()) Orte"))
                        .textCase(nil)
                }
            }
        }
        .onPageGround()
        .navigationTitle("Orte")
    }
}

private struct PassportTripList: View {
    @Environment(AppModel.self) private var model
    var passport: Passport
    var year: Int?
    var act: (PassportAction) -> Void

    var body: some View {
        let shown = passport.overview(year: year)
        List {
            Section {
                PassportTripRows(trips: PassportTrip.make(passport.trips(year: year), model: model), act: act)
            } header: {
                Text(verbatim: [String(localized: "\(shown.tripCount) Reisen"), String(localized: "\(shown.days) Tage"),
                                String(localized: "\(shown.photoCount) \(shown.photoCount.formatted()) Fotos")].joined(separator: " · "))
                    .textCase(nil)
            }
        }
        .onPageGround()
        .navigationTitle(year.map { Text("Reisen \(String($0))") } ?? Text("Deine Reisen"))
    }
}

private struct PassportTripRows: View {
    var trips: [PassportTrip]
    var act: (PassportAction) -> Void

    var body: some View {
        ForEach(trips) { trip in
            if trip.proposal == nil {
                PassportTripRow(trip: trip)
            } else {
                PassportRow { act(.trip(trip.id)) } label: { PassportTripRow(trip: trip) }
            }
        }
    }
}

// MARK: - Home

/// Home stands in the passport and never counts as a visited country (P4-R4, Fuchs 09.12.2026).
private struct PassportHomeList: View {
    @Environment(AppModel.self) private var model
    var passport: Passport
    var act: (PassportAction) -> Void

    var body: some View {
        let home = passport.homeCountry ?? ""
        let photos = model.countryPhotos(home).photoCount
        List {
            Section { Text("Dein Zuhause steht im Pass, zählt aber nicht als bereistes Land.") }
            if !passport.homeTrips.isEmpty {
                Section { PassportTripRows(trips: PassportTrip.make(passport.homeTrips, model: model), act: act) }
            }
            if photos > 0 {
                Section {
                    PassportRow { act(.photos(country: home, place: nil)) } label: {
                        NamedNumber(name: Text("Alle Fotos"), number: Text(photos.formatted()))
                    }
                    .accessibilityIdentifier("passport.home.photos")
                }
            }
        }
        .onPageGround()
        .navigationTitle(Text(verbatim: PassportStyle.countryName(home)))
    }
}

// MARK: - A change of planes

/// Several countries one only changed planes in, each with its question.
private struct PassportTransferList: View {
    var passport: Passport
    var act: (PassportAction) -> Void

    var body: some View {
        List {
            Section {
                ForEach(passport.openTransfers, id: \.self) { code in
                    PassportRow { act(.transfer(code)) } label: { Text(verbatim: PassportStyle.countryName(code)) }
                }
            } footer: {
                Text("Hier bist du nur umgestiegen. Das zählt nicht als bereistes Land, außer du möchtest es.")
            }
        }
        .onPageGround()
        .navigationTitle("Umstiege")
    }
}

/// A country one only changed planes in counts when the user says so, here and only here, and stops counting the same way
/// (P4-R5, Fuchs 17.12.2026).
private struct PassportTransferQuestion: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var code: String
    var passport: Passport
    var act: (PassportAction) -> Void

    var body: some View {
        let name = PassportStyle.countryName(code), counts = passport.country(code)?.isStopover == true
        List {
            Section {
                counts ? Text("Dieses Land zählt mit, obwohl du dort nur umgestiegen bist.")
                    : Text("Hier bist du nur umgestiegen. Das zählt nicht als bereistes Land, außer du möchtest es.")
            }
            Section { PassportTripRows(trips: PassportTrip.make(passport.trips(transferringIn: code), model: model), act: act) }
            Section {
                if counts { PassportRow { act(.country(code)) } label: { Text("Seite im Pass öffnen") } }
                Button {
                    model.countTransfer(code, counts: !counts)
                    dismiss()
                } label: {
                    (counts ? Text("Nicht mehr mitzählen") : Text("\(name) mitzählen")).fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier(counts ? "passport.transfer.off" : "passport.transfer.on")
            } footer: {
                if !counts { Text("Du kannst das hier jederzeit rückgängig machen.") }
            }
        }
        .onPageGround()
        .navigationTitle(Text(verbatim: name))
    }
}
