import AppIntents
import SwiftUI
import WidgetKit

struct Stand: TimelineEntry {
    var date: Date
    var foto: Foto?
    var nr = 0
    var offen = false
    /// l, m, x; with a "B" behind it in the second widget
    var platz = "l"
    var art = "voll"
    /// the widget's real size on this iPhone
    var size = CGSize(width: 344, height: 366)
    var groesse: String { String(platz.prefix(1)) }
}

struct Geber: TimelineProvider {
    /// The first widget is one toggle, the second one button: which of the two iOS moves better.
    let knopf: Bool

    func placeholder(in context: Context) -> Stand { Stand(date: .now, foto: nil, size: context.displaySize) }
    func getSnapshot(in context: Context, completion: @escaping (Stand) -> Void) {
        let now = Date(), platz = context.family.kurz + (knopf ? "B" : ""), found = Ablage.probe().foto(now, context.family.kurz)
        completion(Stand(date: now, foto: found?.0, nr: found?.1 ?? 0, offen: context.isPreview || Ablage.offen(platz), platz: platz, art: Ablage.probe().art?[platz] ?? "voll", size: context.displaySize))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Stand>) -> Void) {
        let probe = Ablage.probe(), now = Date(), kurz = context.family.kurz, platz = kurz + (knopf ? "B" : ""), offen = Ablage.offen(platz)
        Speicher.beobachte("timeline \(platz) offen=\(offen) groesse=\(context.displaySize.width)x\(context.displaySize.height)")
        let moments = [now] + (kurz == "l" ? probe.wechsel(nach: now) : [])
        let entries = moments.map { date in
            let found = probe.foto(date.addingTimeInterval(0.01), kurz)
            return Stand(date: date, foto: found?.0, nr: found?.1 ?? 0, offen: offen, platz: platz, art: probe.art?[platz] ?? "voll", size: context.displaySize)
        }
        if let wippe = probe.wippe, wippe > 0, let found = probe.foto(now, kurz) {
            let steps = [now] + (0..<8).map { Date(timeIntervalSince1970: probe.beginn + Double($0) * probe.schritt) }
            let up = steps.enumerated().map { i, date in
                Stand(date: date, foto: found.0, nr: found.1, offen: i % 2 == 1, platz: platz, art: probe.art?[platz] ?? "voll", size: context.displaySize)
            }
            completion(Timeline(entries: up, policy: .never))
            Ablage.notiere("timeline \(platz) wippt")
            return
        }
        completion(Timeline(entries: entries, policy: .never))
        Ablage.notiere("timeline \(platz) fertig, \(entries.count) Bilder")
    }
}

struct Fensterplatz: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Fensterplatz", provider: Geber(knopf: false)) { Ansicht(stand: $0) }
            .configurationDisplayName("Fensterplatz")
            .description("Ein Tipp aufs Rollo, und draußen liegt eine deiner Reisen.")
            .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLargePortrait])
            .contentMarginsDisabled()
    }
}

struct FensterplatzKnopf: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FensterplatzKnopf", provider: Geber(knopf: true)) { Ansicht(stand: $0) }
            .configurationDisplayName("Fensterplatz, Knopf")
            .description("Nur für den Versuch.")
            .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLargePortrait])
            .contentMarginsDisabled()
    }
}

@main
struct ProbeWidgets: WidgetBundle {
    var body: some Widget {
        Fensterplatz()
        FensterplatzKnopf()
    }
}

extension WidgetFamily {
    var kurz: String { self == .systemMedium ? "m" : self == .systemLarge ? "l" : "x" }
}

struct Ansicht: View {
    let stand: Stand

    var body: some View {
        ZStack(alignment: .bottom) {
            let kipp = Rollo(groesse: stand.platz, auf: !stand.offen)
            if stand.art.hasSuffix("-frei") {
                // The window lies free, a clear button on top of it takes the tap.
                Flaeche(stand: stand, offen: stand.offen)
                Button(intent: kipp) { Color.white.opacity(0.001) }.buttonStyle(Still()).accessibilityLabel(Text(verbatim: "Rollo"))
            } else if stand.art.hasSuffix("-schlicht") {
                Button(intent: kipp) { Flaeche(stand: stand, offen: stand.offen) }.buttonStyle(.plain)
            } else if stand.platz.hasSuffix("B") {
                Button(intent: kipp) { Flaeche(stand: stand, offen: stand.offen) }.buttonStyle(Still())
            } else {
                Toggle(isOn: stand.offen, intent: kipp) { Text(verbatim: "Rollo") }.toggleStyle(Schalter(stand: stand))
            }
            // Open: only the strip with the grip closes the shade, everything below it leads into the trip.
            if stand.offen, let foto = stand.foto, let url = URL(string: "albumprobe://reise/\(foto.id)") {
                Link(destination: url) { Color.white.opacity(0.001) }
                    .frame(height: stand.size.height - (stand.groesse == "m" ? 44 : 62))
                    .accessibilityLabel(Text(verbatim: "\(foto.name), \(foto.wann). Öffnet die Reise"))
            }
        }
        .containerBackground(for: .widget) { Color(red: 0.5, green: 0.49, blue: 0.47) }
    }
}

struct Schalter: ToggleStyle {
    let stand: Stand
    func makeBody(configuration: Configuration) -> some View { Flaeche(stand: stand, offen: configuration.isOn).contentShape(Rectangle()) }
}

struct Still: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.contentShape(Rectangle()) }
}

/// The window in the size this iPhone gives the widget; the pictures are made for 344 points.
struct Flaeche: View {
    let stand: Stand
    let offen: Bool
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let box = Masse.von(stand.groesse).box
        Group {
            if stand.art.hasPrefix("einfach") {
                Einfach(offen: offen)
            } else if let foto = stand.foto {
                if mode == .fullColor {
                    Fenster(foto: foto, nr: stand.nr, offen: offen, groesse: stand.groesse, art: stand.art)
                } else if stand.groesse == "l" {
                    FensterGlas(foto: foto, offen: offen)
                } else {
                    Text(verbatim: foto.name)
                }
            } else {
                Color(red: 0.5, green: 0.49, blue: 0.47)
            }
        }
        .frame(width: box.width, height: box.height)
        .scaleEffect(x: stand.size.width / box.width, y: stand.size.height / box.height)
        .frame(width: stand.size.width, height: stand.size.height)
    }
}

/// The measure for everything else: one bar that goes up and a word that comes in, without any picture.
struct Einfach: View {
    let offen: Bool
    @Environment(\.isLuminanceReduced) private var gedimmt

    var body: some View {
        ZStack(alignment: .top) {
            Color(red: 0.86, green: 0.84, blue: 0.8)
            RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.2, green: 0.35, blue: 0.6)).frame(width: 220, height: 40)
                .offset(y: offen ? 20 : 100)
                .animation(.easeInOut(duration: 1.6), value: offen)
            Text(verbatim: "Offen").font(.system(size: 20, weight: .bold)).opacity(offen ? 1 : 0).offset(y: 70)
                .animation(.easeInOut(duration: 0.5).delay(1), value: offen)
            Text(verbatim: gedimmt ? "gedimmt" : "hell").font(.system(size: 14)).frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}
