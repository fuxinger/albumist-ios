import SwiftUI
import UIKit
import WidgetKit

@main
struct ProbeApp: App {
    var body: some Scene {
        WindowGroup { Haupt() }
    }
}

/// What the flight draws: loaded and unpacked before its first picture.
struct Flugbilder {
    let foto, glas, rollo, wand: UIImage

    init(_ id: String, dunkel: Bool) {
        let k = "s-\(id)-\(dunkel ? "d" : "h")"
        func bild(_ name: String) -> UIImage { Ablage.lies(name).flatMap { $0.preparingForDisplay() ?? $0 } ?? UIImage() }
        foto = bild(id)
        glas = bild("glas-l")
        rollo = bild(k + "-rollo0")
        wand = bild(k + "-wand")
    }
}

struct Haupt: View {
    @State private var foto: Foto?
    /// The photo itself, unpacked once for the flight and the trip.
    @State private var gross: UIImage?
    @State private var bilder: Flugbilder?
    /// The flight: 0 the window as in the widget, 1 the trip.
    @State private var p = 1.0
    /// The photo's place at the top of the trip, as laid out on this iPhone.
    @State private var kopf = CGRect(x: 0, y: 116, width: 402, height: 322)
    @State private var start = 316.0
    @State private var uhr = false
    /// The same window inside the app, to see its movement where nothing holds it back: l, m or x.
    @State private var schau: String?
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            if uhr {
                Uhr().ignoresSafeArea()
            } else if let schau, let bild = Ablage.probe().foto(.now, schau)?.0 {
                Schau(platz: schau, foto: bild).id(schau + bild.id)
            } else if let foto {
                NavigationStack { Reise(foto: foto, gross: gross ?? UIImage(), p: p, kopf: $kopf).toolbar { knoepfe } }.modifier(Erscheint(p: p))
            } else {
                NavigationStack { List { Text(verbatim: "Toskana 2026"); Text(verbatim: "Kopenhagen 2025") }.navigationTitle(Text(verbatim: "Reisen")) }
            }
        }
        .overlay {
            if let foto, let bilder {
                GeometryReader { space in Flug(p: p, foto: foto, bilder: bilder, schirm: space.size, kopf: kopf, start: start) }.ignoresSafeArea()
            }
        }
        .onOpenURL(perform: oeffne)
        .onAppear { Ablage.notiere("app da, weniger bewegung \(UIAccessibility.isReduceMotionEnabled), stromsparen \(ProcessInfo.processInfo.isLowPowerModeEnabled)") }
        .onChange(of: phase) { _, new in
            Ablage.notiere("app \(new)")
            guard new == .active else { return }
            // Two wishes of the recording: the clock instead of the app, and the widget loaded anew.
            let files = FileManager.default
            uhr = files.fileExists(atPath: Ablage.ordner + "uhr")
            schau = files.contents(atPath: Ablage.ordner + "schau").map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
            if files.fileExists(atPath: Ablage.ordner + "neu") {
                try? files.removeItem(atPath: Ablage.ordner + "neu")
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }

    private func oeffne(_ url: URL) {
        let probe = Ablage.probe(), name = url.host() ?? ""
        Ablage.notiere("onOpenURL \(url.absoluteString) zustand=\(UIApplication.shared.applicationState.rawValue)")
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            uhr = false
            schau = nil
            foto = name == "reise" ? probe.fotos[url.lastPathComponent] : nil
            bilder = foto.map { Flugbilder($0.id, dunkel: scheme == .dark) }
            gross = bilder?.foto
            start = probe.start ?? 316
            p = foto == nil ? 1 : 0
        }
        guard foto != nil else { return }
        Ablage.notiere("fenster steht")
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(probe.warte ?? 430))
            Ablage.notiere("flug beginnt, foto oben \(kopf)")
            withAnimation(.linear(duration: probe.dauer ?? 1.05)) { p = 1 } completion: {
                bilder = nil
                Ablage.notiere("flug fertig")
            }
        }
    }

    @ToolbarContentBuilder private var knoepfe: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { Button("Zurück", systemImage: "chevron.left") { foto = nil } }
        ToolbarItem(placement: .topBarTrailing) { Button("Auswählen") {} }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) { Button("Mehr", systemImage: "ellipsis") {} }
    }
}

/// The widget's own view, unchanged, on a plain ground inside the app; a tap moves the shade.
struct Schau: View {
    let platz: String
    let foto: Foto
    @State private var offen = false

    var body: some View {
        let box = Masse.von(platz).box
        ZStack {
            Color(red: 0.36, green: 0.4, blue: 0.46).ignoresSafeArea()
            Fenster(foto: foto, nr: 0, offen: offen, groesse: platz)
                .frame(width: box.width, height: box.height)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .contentShape(Rectangle())
                .onTapGesture {
                    offen.toggle()
                    Ablage.notiere("schau \(platz) offen=\(offen)")
                }
        }
    }
}

/// Behind the frame that rushes past, the trip's page comes in.
struct Erscheint: ViewModifier, Animatable {
    var p: Double
    var animatableData: Double { get { p } set { p = newValue } }
    func body(content: Content) -> some View { content.opacity(Flugstand.teil(p, 0.3, 0.55)) }
}

/// The trip's text waits below the photo and moves up with the photo's lower edge.
struct Rutscht: ViewModifier, Animatable {
    var p: Double
    let weit: Double
    var animatableData: Double { get { p } set { p = newValue } }
    func body(content: Content) -> some View { content.offset(y: weit * (1 - Flugstand.teil(p, 0.70, 1))) }
}

/// Through the window into the trip: the frame is nearer than the view, so it rushes past; the photo settles straight into its place.
struct Flug: View, Animatable {
    var p: Double
    let foto: Foto
    let bilder: Flugbilder
    let schirm: CGSize
    let kopf: CGRect
    let start: Double
    @Environment(\.colorScheme) private var scheme
    var animatableData: Double { get { p } set { p = newValue } }

    var body: some View {
        let f = Flugstand(p, foto, schirm: schirm, kopf: kopf, start: start), m = Masse.l, o = m.oeffnung, rollo = m.rollos[0], dunkel = scheme == .dark
        ZStack(alignment: .topLeading) {
            Image(uiImage: bilder.foto).resizable()
                .frame(width: schirm.width, height: schirm.width / foto.form)
                .scaleEffect(f.foto.width / schirm.width, anchor: .topLeading)
                .offset(x: f.foto.minX, y: f.foto.minY)
                .frame(width: schirm.width, height: schirm.height, alignment: .topLeading)
                .mask(alignment: .topLeading) { Rectangle().frame(width: schirm.width, height: max(f.unten - f.oben, 0)).offset(y: f.oben) }
            Spielknopf().position(x: kopf.midX, y: kopf.midY).opacity(Flugstand.teil(p, 0.8, 1))
            ZStack(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    Image(uiImage: bilder.glas).resizable().frame(width: o.width, height: o.height).opacity(f.scheibe)
                    Image(uiImage: bilder.rollo).resizable().frame(width: rollo.width, height: rollo.height).offset(x: rollo.minX, y: rollo.minY - m.weg)
                }
                .frame(width: o.width, height: o.height, alignment: .topLeading)
                .clipped()
                .offset(x: o.minX, y: o.minY)
                // The wall goes on beyond the widget's edge.
                rand(0, dunkel).frame(width: m.box.width, height: 1500).offset(y: -1499.4)
                rand(1, dunkel).frame(width: m.box.width, height: 1500).offset(y: m.box.height - 0.6)
                Image(uiImage: bilder.wand).resizable().frame(width: m.box.width, height: m.box.height)
                Worte(name: foto.name, wann: foto.wann, offen: true, groesse: "l", dunkel: dunkel).frame(width: m.box.width, height: m.box.height).opacity(f.worte)
            }
            .frame(width: m.box.width, height: m.box.height, alignment: .topLeading)
            .scaleEffect(f.k, anchor: UnitPoint(x: o.midX / m.box.width, y: o.midY / m.box.height))
            .offset(x: f.mitte.x - o.midX, y: f.mitte.y - o.midY)
        }
        .frame(width: schirm.width, height: schirm.height, alignment: .topLeading)
        .clipped()
        .allowsHitTesting(false)
    }

    private func rand(_ i: Int, _ dunkel: Bool) -> Color {
        guard let c = foto.rand[dunkel ? "d" : "h"], c.count == 2 else { return .gray }
        return Color(red: c[i][0] / 255, green: c[i][1] / 255, blue: c[i][2] / 255)
    }
}

/// Plays the trip's film; the flight brings it along.
struct Spielknopf: View {
    var body: some View {
        Image(systemName: "play.fill").font(.system(size: 25)).foregroundStyle(.white).frame(width: 64, height: 64).glassEffect(.regular, in: .circle)
    }
}

/// The trip's page, rebuilt for the recording only, with the measures of Albumist's own (screenshots of the real app, 24.12.2026).
struct Reise: View {
    let foto: Foto
    let gross: UIImage
    let p: Double
    @Binding var kopf: CGRect
    @Environment(\.colorScheme) private var scheme
    private let tage: [(String, [String], Int)] = [("Freitag, 18. September", ["morgen", "stadt", "huegel"], 33),
                                                   ("Samstag, 19. September", ["mittag", "siena", "dom"], 41),
                                                   ("Sonntag, 20. September", ["arno", "bruecke", "daemmer"], 28)]

    var body: some View {
        GeometryReader { space in
            let wide = space.size.width, tief = Flugstand.deckt(foto, kopf, foto.mitte).maxY
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ganz.frame(width: wide, height: wide * 0.8, alignment: .top).clipped()
                        .overlay { Spielknopf() }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if $0.minY > 60 { kopf = $0 } }
                    inhalt.modifier(Rutscht(p: p, weit: max(tief - kopf.maxY, 0)))
                }
            }
            .background(alignment: .top) {
                // The photo's own light in the bar and behind the title.
                bild("k-" + foto.id).frame(width: wide, height: 640).blur(radius: 60).opacity(scheme == .dark ? 0.45 : 0.3)
                    .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
                    .ignoresSafeArea()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The whole photo, moved so that the part the trip shows lies on top.
    private var ganz: some View {
        let r = Flugstand.deckt(foto, CGRect(origin: .zero, size: kopf.size), foto.mitte)
        return Image(uiImage: gross).resizable().frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
            .frame(width: kopf.width, height: kopf.height, alignment: .topLeading)
    }

    private var inhalt: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "Toskana 2026").font(.system(size: 28, weight: .bold)).padding(.horizontal, 16).padding(.top, 18)
            Text(verbatim: "September · 9 Tage · 312 Fotos").font(.system(size: 15)).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.top, 3).padding(.bottom, 12)
            ForEach(tage, id: \.0) { tag in
                HStack {
                    Text(verbatim: tag.0).font(.system(size: 17, weight: .semibold))
                    Spacer()
                    Text(verbatim: "\(tag.2) Fotos").font(.system(size: 15)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16).padding(.vertical, 9)
                HStack(spacing: 2) {
                    ForEach(tag.1, id: \.self) { name in Color.clear.aspectRatio(1, contentMode: .fit).overlay { bild("k-" + name) }.clipped() }
                }
                .padding(.bottom, 12)
            }
        }
    }

    @ViewBuilder private func bild(_ name: String) -> some View {
        if let image = Ablage.lies(name) { Image(uiImage: image).resizable() }
    }
}

/// The clock as black and white fields, milliseconds in 48 bits: so a recording knows the time of each of its pictures.
struct Uhr: View {
    var body: some View {
        TimelineView(.animation) { _ in
            let ms = UInt64(Date().timeIntervalSince1970 * 1000)
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.red))
                for i in 0..<48 {
                    let field = CGRect(x: 41 + Double(i % 8) * 40, y: 300 + Double(i / 8) * 40, width: 40, height: 40)
                    context.fill(Path(field), with: .color(ms >> UInt64(47 - i) & 1 == 1 ? .white : .black))
                }
            }
        }
    }
}
