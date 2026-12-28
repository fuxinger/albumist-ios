import SwiftUI
import AlbumistCore
import AlbumistMap

/// The words of the open page as rows below the book at the accessibility text sizes: the page itself is a drawing whose print
/// does not grow. VoiceOver finds them here too.
struct PassportPageRows: View {
    var page: Passport.Page
    var passport: Passport
    var year: Int?
    /// `PassportFact.make`
    var tripNames: [AlbumistID: String]
    var act: (PassportAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch page {
            case .overview: overview
            case .map: map
            case .stamps(let index): stamps(index)
            case .country(let code):
                if let country = passport.country(code) { facts(country) }
            case .next:
                row(Text("Platz für dein nächstes Land"),
                    Text("Kommst du aus einem neuen Land zurück, stempelt Albumist es hier ein, sobald die Fotos auf deinem iPhone sind."))
            }
        }
        .foregroundStyle(PassportStyle.ink)
    }

    @ViewBuilder
    private var overview: some View {
        let shown = passport.overview(year: year), number = shown.countryCodes.count
        if passport.countries.isEmpty {
            row(Text("Noch kein Stempel"), Text("Er kommt mit deiner ersten Reise ins Ausland."))
        } else if number > 0 {
            title(Text("\(number) Länder"))
            row(year == nil ? Text("Alle Länder") : Text("Länder \(String(year ?? 0))"), nil, .countries)
        }
        ForEach(PassportFact.make(passport, year: year, names: tripNames)) { fact in row(Text(verbatim: fact.value), fact.name, fact.action) }
        if year == nil { home }
    }

    @ViewBuilder
    private var map: some View {
        let countries = passport.countries(year: year)
        title(year.map { Text("Weltkarte \(String($0))") } ?? Text("Weltkarte"))
        ForEach(countries.reversed()) { country in
            row(Text(verbatim: "\(country.number). \(PassportStyle.countryName(country.code))"), Text(verbatim: String(country.firstDay.year)),
                .country(country.code))
        }
        if year == nil {
            home
            ForEach(passport.openTransfers, id: \.self) { code in
                row(Text(verbatim: PassportStyle.countryName(code)), Text("nur umgestiegen, zählt nicht mit"), .question(code))
            }
        }
    }

    @ViewBuilder
    private func stamps(_ index: Int) -> some View {
        let stamps = passport.stamps(on: index)
        if stamps.isEmpty, passport.asked.isEmpty { row(Text("Noch kein Stempel"), Text("Er kommt mit deiner ersten Reise ins Ausland.")) }
        ForEach(stamps) { country in
            row(Text(verbatim: PassportStyle.countryName(country.code)), Text("erster Besuch \(month(country))"), .country(country.code))
        }
        ForEach(passport.asked(on: index)) { country in
            row(Text(verbatim: PassportStyle.countryName(country.code)), Text("Warst du hier?"), .question(country.code))
        }
    }

    @ViewBuilder
    private func facts(_ country: Passport.Country) -> some View {
        title(Text(verbatim: PassportStyle.countryName(country.code)))
        row(country.isStopover ? Text("Zwischenstopp: \(month(country))") : Text("Erster Besuch: \(month(country))"), nil)
        row(Text(verbatim: PassportWords.facts(country)), country.towns.count > 1 ? Text(verbatim: PassportWords.towns(country)) : nil)
    }

    @ViewBuilder
    private var home: some View {
        if let home = passport.homeCountry { row(Text("Zuhause: \(PassportStyle.countryName(home))"), Text("zählt nicht mit"), .home) }
    }

    private func month(_ country: Passport.Country) -> String { country.firstMonth.formatted(.dateTime.month(.wide).year()) }

    private func title(_ text: Text) -> some View {
        text.font(.title2.weight(.bold)).padding(.top, 6).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func row(_ text: Text, _ under: Text?, _ action: PassportAction? = nil) -> some View {
        let words = HStack(spacing: Theme.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                text.font(.body)
                under?.font(.subheadline).foregroundStyle(PassportStyle.deskNote)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if action != nil { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true) }
        }
        .padding(.vertical, 12).frame(minHeight: 44).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        if let action {
            Button { act(action) } label: { words }.buttonStyle(.plain)
        } else {
            words
        }
        Divider()
    }
}

struct PassportChevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).opacity(0.75).accessibilityHidden(true)
    }
}
