import AppIntents
import Photos
import SwiftUI
import WidgetKit

enum ReiseWahl: String, AppEnum {
    case automatisch, toskana, kopenhagen, lissabon, dolomiten
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Reise"
    static let caseDisplayRepresentations: [ReiseWahl: DisplayRepresentation] = [
        .automatisch: "Jeden Tag eine andere", .toskana: "Toskana, September 2026", .kopenhagen: "Kopenhagen, August 2025",
        .lissabon: "Lissabon, Mai 2023", .dolomiten: "Dolomiten, Juni 2021",
    ]
}

struct Wahl: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Reisefoto" }
    static var description: IntentDescription { "Zeigt ein Foto deiner Reisen." }
    @Parameter(title: "Reise", default: .automatisch) var reise: ReiseWahl
}

struct Stand: TimelineEntry {
    var date: Date
    var bild: Bild?
}

struct Geber: AppIntentTimelineProvider {
    /// The second kind, for two small widgets with two trips side by side.
    var zweite = false

    func placeholder(in context: Context) -> Stand { Stand(date: .now, bild: nil) }
    func snapshot(for configuration: Wahl, in context: Context) async -> Stand {
        notiere(context)
        return Stand(date: .now, bild: Probe.lies().bild(.now, groesse(context)))
    }
    func timeline(for configuration: Wahl, in context: Context) async -> Timeline<Stand> {
        notiere(context)
        let probe = Probe.lies(), now = Date(), size = groesse(context)
        guard probe.folge.count > 1 else { return Timeline(entries: [Stand(date: now, bild: probe.bild(now, size))], policy: .never) }
        let first = (now.timeIntervalSince1970 / probe.schritt).rounded(.down) * probe.schritt
        let entries = (0..<60).map { n in
            let date = Date(timeIntervalSince1970: first + Double(n) * probe.schritt)
            return Stand(date: n == 0 ? now : date, bild: probe.bild(date.addingTimeInterval(0.01), size))
        }
        return Timeline(entries: entries, policy: .atEnd)
    }
    private func groesse(_ context: Context) -> String { context.family.kurz + (zweite ? "2" : "") }
    /// The real size of each family on this iPhone.
    private func notiere(_ context: Context) {
        let line = "\(context.family) \(context.displaySize.width) x \(context.displaySize.height) vorschau=\(context.isPreview)\n"
        let path = Probe.ordner + "out/masse.txt"
        let old = FileManager.default.contents(atPath: path) ?? Data()
        try? (old + Data(line.utf8)).write(to: URL(fileURLWithPath: path))
        // Does the app's permission reach its widget?
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite), options = PHFetchOptions()
        options.fetchLimit = 3
        let assets = PHAsset.fetchAssets(with: .image, options: options)
        let found = "status \(status.rawValue) (3 = all, 4 = some), photos read \(assets.count), first \(assets.firstObject?.pixelWidth ?? 0) px\n"
        try? Data(found.utf8).write(to: URL(fileURLWithPath: Probe.ordner + "out/photokit.txt"))
    }
}

struct ProbeWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Reisefoto", intent: Wahl.self, provider: Geber()) { entry in
            Ansicht(stand: entry)
        }
        .configurationDisplayName("Reisefoto")
        .description("Sieh, was du auf Reisen um diese Uhrzeit gesehen hast.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLargePortrait])
        .contentMarginsDisabled()
    }
}

struct ProbeWidget2: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Reisefoto2", intent: Wahl.self, provider: Geber(zweite: true)) { entry in
            Ansicht(stand: entry)
        }
        .configurationDisplayName("Reisefoto, zweites")
        .description("Nur für die Aufnahme.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

@main
struct ProbeWidgets: WidgetBundle {
    var body: some Widget {
        ProbeWidget()
        ProbeWidget2()
    }
}

extension WidgetFamily {
    var kurz: String {
        switch self {
        case .systemSmall: "s"
        case .systemMedium: "m"
        case .systemLarge: "l"
        default: "x"
        }
    }
}

struct Ansicht: View {
    let stand: Stand
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let bild = stand.bild {
                if mode == .fullColor { Voll(bild: bild, family: family.kurz) } else { Abzug(bild: bild, family: family.kurz) }
            } else {
                Leer()
            }
        }
        .containerBackground(for: .widget) { Color(red: 0.13, green: 0.16, blue: 0.15) }
        .widgetURL(URL(string: "albumprobe://reise/\(stand.bild?.id ?? "")"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: stand.bild.map { "\($0.name), \($0.wann), aufgenommen um \($0.uhr) Uhr" } ?? "Meine Reisen"))
        .accessibilityHint(Text(verbatim: "Öffnet die Reise in Albumist"))
    }
}

/// The photo fills the widget; the name stands behind what stands in front of the sky.
struct Voll: View {
    let bild: Bild
    let family: String
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { space in
            let lage = bild.lage[family] ?? Lage(), box = space.size, small = family == "s"
            let whole = CGRect(origin: .zero, size: box), photo = lage.photo(bild.form, in: whole)
            let foot = CGFloat(lage.ny) * box.height
            // More contrast in the settings: seven to one.
            let fuss = contrast == .increased ? 1 - (1 - (lage.fuss ?? 0.4)) * 0.76 : lage.fuss ?? 0.4
            ZStack(alignment: .topLeading) {
                Color.clear
                schicht("", photo, whole)
                if lage.dark > 0 {
                    LinearGradient(stops: [.init(color: .black.opacity(lage.dark), location: 0), .init(color: .black.opacity(lage.dark), location: 0.72),
                                           .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: foot + lage.size)
                        .transition(.opacity).id("dunkel-" + bild.id)
                }
                if lage.unten != true {
                    Text(verbatim: bild.name)
                        .filmName(lage.size)
                        .shadow(color: .black.opacity(0.45), radius: 9)
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                        .alignmentGuide(.top) { $0[.firstTextBaseline] - foot }
                        .alignmentGuide(.leading) { $0.width / 2 - box.width * lage.nx }
                    if bild.vorn { schicht("-vorn", photo, whole) }
                }
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(fuss), location: 0.6),
                                           .init(color: .black.opacity(fuss), location: 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: (small ? 58 : 76) + (lage.unten == true ? lage.size * 1.5 : 0))
                }
                .transition(.opacity).id("fuss-" + bild.id)
                VStack(alignment: .leading, spacing: small ? 0 : 1) {
                    Spacer(minLength: 0)
                    if lage.unten == true { Text(verbatim: bild.name).filmName(lage.size).shadow(color: .black.opacity(0.4), radius: 7) }
                    Zeile(bild: bild, family: family)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.4), radius: 3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(small ? 14 : 16)
            }
            .frame(width: box.width, height: box.height)
            .clipped()
        }
    }

    private func schicht(_ part: String, _ photo: CGRect, _ whole: CGRect) -> some View {
        Image(uiImage: Foto.teil(bild.id + part, photo: photo, part: whole))
            .resizable()
            .frame(width: whole.width, height: whole.height)
            .transition(.opacity)
            .id(bild.id + part)
    }
}

/// Month, year and the time of day the photo was taken; it grows with the user's text size and says less instead.
struct Zeile: View {
    let bild: Bild
    let family: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(family == "s" ? Array(bild.zeilen.dropFirst()) : bild.zeilen, id: \.self) { Text(verbatim: $0).lineLimit(1) }
        }
        .font(.system(family == "s" ? .caption : family == "m" ? .footnote : .subheadline, weight: .semibold))
        .contentTransition(.numericText())
    }
}

/// Tinted and clear: the photo as a print on the glass, in its own colours; its subject comes out over the print's edge, before the name.
struct Abzug: View {
    let bild: Bild
    let family: String

    var body: some View {
        GeometryReader { space in
            let lage = bild.abzug?[family] ?? bild.lage[family] ?? Lage(), box = space.size, small = family == "s", wide = family == "m"
            let side: CGFloat = small ? 12 : 14, foot: CGFloat = small ? 30 : wide ? 14 : 38, round: CGFloat = small ? 12 : 14
            let top = CGFloat(lage.ny) * box.height, left = wide ? box.width * 0.45 : side
            let card = CGRect(x: left, y: top, width: box.width - left - side, height: box.height - top - foot), photo = lage.photo(bild.form, in: card)
            let over = CGRect(x: card.minX, y: 0, width: card.width, height: card.maxY)
            ZStack(alignment: .topLeading) {
                Color.clear
                schicht("", photo, card).clipShape(RoundedRectangle(cornerRadius: round, style: .continuous)).offset(x: card.minX, y: card.minY)
                Text(verbatim: bild.name)
                    .filmName(lage.size)
                    .widgetAccentable()
                    .alignmentGuide(.top) { $0[.firstTextBaseline] - top - lage.size * 0.16 }
                    .alignmentGuide(.leading) { wide ? -side - 2 : $0.width / 2 - box.width * lage.nx }
                if bild.vorn, lage.unten != true {
                    schicht("-vorn", photo, over)
                        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: round, bottomTrailingRadius: round, style: .continuous))
                        .offset(x: over.minX)
                }
                if wide {
                    VStack(alignment: .leading, spacing: 2) {
                        Spacer(minLength: 0)
                        Text(verbatim: bild.wann)
                        Text(verbatim: "\(bild.uhr) Uhr")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.leading, side + 2).padding(.bottom, side + 2)
                } else {
                    Zeile(bild: bild, family: family)
                        .alignmentGuide(.top) { $0[VerticalAlignment.center] - (box.height - foot / 2 - 1) }
                        .padding(.leading, side + 2)
                }
            }
            .frame(width: box.width, height: box.height)
        }
    }

    private func schicht(_ part: String, _ photo: CGRect, _ rect: CGRect) -> some View {
        Image(uiImage: Foto.teil(bild.id + part, photo: photo, part: rect))
            .resizable()
            .widgetAccentedRenderingMode(.fullColor)
            .frame(width: rect.width, height: rect.height)
    }
}

/// No trip yet, no access, or the iPhone is locked: the closed album.
struct Leer: View {
    var body: some View {
        ZStack {
            Color(red: 0.16, green: 0.33, blue: 0.29)
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color(red: 0.78, green: 0.64, blue: 0.40), lineWidth: 1).padding(10)
            RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color(red: 0.78, green: 0.64, blue: 0.40), lineWidth: 0.6).padding(13)
            Text(verbatim: "Meine Reisen").font(.system(size: 19, weight: .semibold, design: .serif)).foregroundStyle(Color(red: 0.86, green: 0.73, blue: 0.50))
        }
    }
}
