import SwiftUI
import AlbumistCore
import AlbumistMap

/// The first page, like the data page of a passport: how many countries, and behind each number what it is made of.
struct PassportOverviewPage: View {
    var passport: Passport
    var year: Int?
    var isShared: Bool
    /// The cover still lies on it: the number counts up once it has opened.
    var isCovered: Bool
    /// `PassportFact.make`
    var tripNames: [AlbumistID: String]
    var act: (PassportAction) -> Void
    @Environment(\.passportPrinting) private var printing

    var body: some View {
        let shown = passport.overview(year: year), countries = printing?.count ?? shown.countryCodes.count
        ZStack(alignment: .topLeading) {
            PassportPageHead(title: year == nil ? Text("Übersicht") : Text("Mein Reisejahr"), side: Text(verbatim: "Albumist"))
            PassportGlobeView(countries: shown.countryCodes, home: isShared ? nil : passport.homeCountry)
                .onPage(x: 24, y: 40, width: 112, height: 144)
            headline(shown, countries: countries)
                .onPage(x: 154, y: 38, width: 171)
            if passport.countries.isEmpty {
                Text("Dein erster Stempel kommt mit deiner ersten Reise ins Ausland. Albumist erkennt sie an deinen Fotos, auf diesem iPhone.")
                    .font(.system(size: 15.5)).lineSpacing(3)
                    .onPage(x: 24, y: 212, width: 297)
            }
            if year != nil, let names = names(shown) {
                Text(verbatim: names).font(PassportStyle.serif(names.count > 34 ? 20 : 26)).foregroundStyle(PassportStyle.petrol)
                    .lineLimit(3).minimumScaleFactor(0.8)
                    .onPage(x: 24, y: 196, width: 303, height: 70)
            }
            grid(PassportFact.make(passport, year: year, isShared: isShared, names: tripNames))
                .onPage(x: 24, y: passport.countries.isEmpty ? 318 : year == nil ? 220 : 268, width: 303)
            machineLines
        }
    }

    // MARK: The big number

    @ViewBuilder
    private func headline(_ shown: Passport.Overview, countries: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if passport.countries.isEmpty {
                Text("Noch kein Stempel").font(PassportStyle.serif(27)).foregroundStyle(PassportStyle.petrol)
                    .padding(.top, 12)
                    .accessibilityAddTraits(.isHeader)
            } else {
                // A year without a country abroad counts its trips instead of showing a big 0.
                let onlyTrips = countries == 0 && printing == nil, number = onlyTrips ? shown.tripCount : countries
                let word = PassportWords.unit(number, trips: onlyTrips)
                let block = VStack(alignment: .leading, spacing: 0) {
                    PassportCount(value: isCovered ? 0 : Double(number), onlyTrips: onlyTrips, opens: !isShared)
                        .animation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.9), value: isCovered)
                    Text(verbatim: since(shown, onlyTrips: onlyTrips)).font(.system(size: 15)).foregroundStyle(PassportStyle.note).padding(.top, 3)
                }
                if isShared {
                    block
                } else {
                    Button { act(onlyTrips ? .trips : .countries) } label: { block.contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: "\(number) \(word), \(since(shown, onlyTrips: onlyTrips))"))
                        .accessibilityHint(onlyTrips ? Text("Zeigt die Reisen") : Text("Zeigt die Länder"))
                        .accessibilityAddTraits(.isButton)
                }
            }
            if !isShared, year == nil, let home = passport.homeCountry {
                Button { act(.home) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "house.fill").font(.system(size: 11))
                        Text("Zuhause: \(PassportStyle.shortCountryName(home))").lineLimit(1).minimumScaleFactor(0.8)
                        PassportChevron()
                    }
                    .font(.system(size: 14.5)).foregroundStyle(PassportStyle.petrol)
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Zeigt, wie dein Zuhause zählt"))
            }
        }
    }

    private func since(_ shown: Passport.Overview, onlyTrips: Bool) -> String {
        if let year {
            if onlyTrips, !isShared, let home = passport.homeCountry { return "\(PassportStyle.countryName(home)) · \(year)" }
            return String(localized: "im Jahr \(String(year))")
        }
        return shown.sinceYear.map { String(localized: "unterwegs seit \(String($0))") } ?? ""
    }

    /// The year's countries by name; a shared picture names countries, never a trip at home.
    private func names(_ shown: Passport.Overview) -> String? {
        let names = shown.countryCodes.map(PassportStyle.countryName)
        guard !names.isEmpty else { return nil }
        guard names.count > 5 else { return names.joined(separator: ", ") }
        return names.prefix(4).joined(separator: ", ") + " " + String(localized: "und \(names.count - 4) weitere")
    }

    // MARK: The fields

    private func grid(_ fields: [PassportFact]) -> some View {
        let column = GridItem(.flexible(), spacing: 16, alignment: .topLeading)
        return LazyVGrid(columns: [column, column], alignment: .leading, spacing: 6) {
            ForEach(fields) { field in
                if let action = field.action, !isShared {
                    Button { act(action) } label: { words(field, opens: true) }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityHint(field.hint)
                        .accessibilityAddTraits(.isButton)
                } else {
                    words(field, opens: false).accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// No line break here.
    private static let tie = "\u{00A0}"
    private var chevron: Text { Text(Image(systemName: "chevron.right")).font(.system(size: 10, weight: .semibold)) }

    private func words(_ field: PassportFact, opens: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            field.name.font(.system(size: 11, weight: .semibold)).tracking(1.1).textCase(.uppercase).foregroundStyle(PassportStyle.note)
                .lineLimit(1).minimumScaleFactor(0.75)
            // The chevron stays with the last word, also when the line breaks.
            (opens ? Text("\(field.value + Self.tie)\(chevron)") : Text(verbatim: field.value))
                .font(.system(size: 15.5, weight: .medium)).monospacedDigit()
                .foregroundStyle(opens ? PassportStyle.petrol : PassportStyle.ink)
                .lineLimit(2).minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .topLeading)
        .contentShape(Rectangle())
    }

    /// The two lines a border's machine reads. For the eye alone.
    private var machineLines: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(passport.machineLines(year: year, words: PassportStyle.words).enumerated()), id: \.offset) { _, line in
                Text(verbatim: line).font(.system(size: 11.6, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.5)
            }
        }
        .opacity(0.74)
        .padding(.leading, 24).padding(.trailing, 14).padding(.top, 8).padding(.bottom, 6)
        .frame(width: PassportStyle.page.width, alignment: .leading)
        .background(PassportStyle.ink.opacity(0.04))
        .overlay(alignment: .top) { Rectangle().fill(PassportStyle.ink.opacity(0.16)).frame(height: 0.5) }
        .frame(height: PassportStyle.page.height - 34, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

/// The big number with its word, counting through every number on its way.
private struct PassportCount: View, Animatable {
    var value: Double
    var onlyTrips: Bool
    var opens: Bool

    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        let number = Int(value.rounded())
        VStack(alignment: .leading, spacing: 0) {
            Text(number.formatted())
                .font(PassportStyle.serif(88)).tracking(-1.8).monospacedDigit()
                .foregroundStyle(PassportStyle.petrol)
                .frame(height: 86)
                .padding(.top, 6)
            HStack(spacing: 6) {
                Text(verbatim: PassportWords.unit(number, trips: onlyTrips)).font(PassportStyle.serif(23)).lineLimit(1).minimumScaleFactor(0.7)
                if opens { PassportChevron() }
            }
        }
    }
}

/// The picture of the holder, in this passport: the globe with the visited countries, under a shimmer like a real one's foil.
struct PassportGlobeView: View {
    var countries: [String]
    var home: String?
    @State private var geography = PassportGeography.shared
    @Environment(\.colorSchemeContrast) private var contrast

    static let radius = 46.0
    private static let gold = Gradient(colors: [Color(red: 0.97, green: 0.86, blue: 0.71), Color(red: 0.91, green: 0.65, blue: 0.42),
                                                Color(red: 0.80, green: 0.50, blue: 0.29)])
    private static let foil: [Gradient.Stop] = [.init(color: .clear, location: 0.2), .init(color: .pink.opacity(0.22), location: 0.38),
                                                .init(color: .cyan.opacity(0.24), location: 0.5), .init(color: .yellow.opacity(0.22), location: 0.62),
                                                .init(color: .clear, location: 0.8)]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        Canvas { context, size in
            let disc = CGRect(x: size.width / 2 - Self.radius, y: size.height / 2 - Self.radius, width: Self.radius * 2, height: Self.radius * 2)
            let globe = Path(ellipseIn: disc)
            context.fill(globe, with: .color(PassportStyle.petrol.opacity(0.1)))
            if let drawn = geography.globes[PassportGeography.globeKey(countries, home: home)] {
                var inside = context
                inside.clip(to: globe)
                inside.translateBy(x: size.width / 2, y: size.height / 2)
                inside.stroke(drawn.graticule, with: .color(PassportStyle.petrol.opacity(0.28)), lineWidth: 0.4)
                inside.fill(drawn.land, with: .color(PassportStyle.petrol.opacity(0.16)))
                inside.stroke(drawn.land, with: .color(PassportStyle.petrol.opacity(0.4)), lineWidth: 0.3)
                let corner = CGPoint(x: Self.radius, y: Self.radius)
                inside.fill(drawn.visited, with: .linearGradient(Self.gold, startPoint: CGPoint(x: -corner.x, y: -corner.y), endPoint: corner))
                inside.stroke(drawn.visited, with: .color(PassportStyle.petrol.opacity(0.45)), lineWidth: 0.3)
            }
            context.stroke(globe, with: .color(PassportStyle.petrol.opacity(0.7)), lineWidth: 0.9)
            context.stroke(Path(ellipseIn: disc.insetBy(dx: -5, dy: -5)), with: .color(PassportStyle.petrol.opacity(0.3)), lineWidth: 0.5)
        }
        .background(PassportStyle.petrol.opacity(0.06))
        .overlay {
            if contrast != .increased {
                LinearGradient(stops: Self.foil, startPoint: .topLeading, endPoint: .bottomTrailing).blendMode(.overlay)
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(PassportStyle.petrol.opacity(0.4), lineWidth: 1)
            shape.inset(by: 4).strokeBorder(PassportStyle.petrol.opacity(0.3), lineWidth: 0.6)
        }
        .task(id: PassportGeography.globeKey(countries, home: home) + (geography.world == nil ? "" : "+")) {
            await geography.makeGlobe(over: countries, home: home)
        }
        .accessibilityHidden(true)
    }
}
