import SwiftUI
import UIKit
import WidgetKit

/// One rendered layer, as large as the space it gets.
struct Lage: View {
    let name: String

    var body: some View {
        if let image = Ablage.lies(name) { Image(uiImage: image).resizable() } else { Color.clear }
    }
}

extension View {
    /// Another photo comes over the old one, which stays until it is covered: `nr` grows from photo to photo.
    func blendet(_ id: String, _ nr: Int) -> some View {
        self.id(id).zIndex(Double(nr))
            .transition(.asymmetric(insertion: .opacity.animation(.easeInOut(duration: 1.1)), removal: .opacity.animation(.linear(duration: 0.05).delay(1.1))))
    }
}

/// The airplane window in its layers, back to front: photo, dazzle, panes, shades, wall in open light, wall in the first dazzle, wall with the shade
/// down, words. Every movement is one animation between two states, two seconds at most.
struct Fenster: View {
    let foto: Foto
    let nr: Int
    let offen: Bool
    let groesse: String
    var art = "voll"
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if art.hasPrefix("ruhig") || art.hasPrefix("eine") { Ruhig(foto: foto, offen: offen, groesse: groesse, eine: art.hasPrefix("eine")) } else { voll }
    }

    private var voll: some View {
        let masse = Masse.von(groesse), vor = groesse == "l" ? "s" : groesse == "m" ? "t" : "u", dunkel = scheme == .dark
        let n = "\(vor)-\(foto.id)", k = "\(n)-\(dunkel ? "d" : "h")"
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                ZStack { Lage(name: n).blendet(n, nr) }
                    .scaleEffect(offen ? 1 : 1.06)
                    .animation(.easeOut(duration: offen ? 1.95 : 0.9), value: offen)
                ZStack { Lage(name: n + "-hell").blendet(n + "-hell", nr) }
                    .opacity(offen ? 0 : 1)
                    .animation(offen ? .easeInOut(duration: 1.65).delay(0.3) : .easeInOut(duration: 0.4).delay(0.2), value: offen)
                Lage(name: "glas-" + groesse)
                ForEach(Array(masse.rollos.enumerated()), id: \.offset) { i, r in
                    ZStack { Lage(name: "\(k)-rollo\(i)").blendet("\(k)-rollo\(i)", nr) }
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX, y: r.minY - (offen ? masse.weg : 0))
                        .animation(Self.rollo(offen).delay(Double(i) * (offen ? 0.14 : 0.06)), value: offen)
                }
            }
            .frame(width: masse.oeffnung.width, height: masse.oeffnung.height, alignment: .topLeading)
            .clipped()
            .offset(x: masse.oeffnung.minX, y: masse.oeffnung.minY)
            ZStack { Lage(name: k + "-wand").blendet(k + "-wand", nr) }
            ZStack { Lage(name: k + "-blitz").blendet(k + "-blitz", nr) }
                .opacity(offen ? 0 : 1)
                .animation(offen ? .easeInOut(duration: 1.33).delay(0.42) : .linear(duration: 0.05).delay(0.85), value: offen)
            ZStack { Lage(name: k + "-zu").blendet(k + "-zu", nr) }
                .opacity(offen ? 0 : 1)
                .animation(offen ? .easeInOut(duration: 0.6).delay(0.02) : .easeInOut(duration: 0.68).delay(0.12), value: offen)
            Worte(name: foto.name, wann: foto.wann, offen: offen, groesse: groesse, dunkel: dunkel)
        }
        .frame(width: masse.box.width, height: masse.box.height, alignment: .topLeading)
        .clipped()
    }

    /// A hand pushes the shade up and it stops softly (damping 6.2, frequency 4.6); down it simply slides.
    static func rollo(_ auf: Bool) -> Animation {
        auf ? .interpolatingSpring(mass: 1, stiffness: 6.2 * 6.2 + 4.6 * 4.6, damping: 12.4, initialVelocity: 0) : .easeInOut(duration: 0.62)
    }
}

/// The same window without the change from photo to photo: every layer simply lies there. "eine": one movement for all of them.
struct Ruhig: View {
    let foto: Foto
    let offen: Bool
    let groesse: String
    let eine: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let masse = Masse.von(groesse), vor = groesse == "l" ? "s" : groesse == "m" ? "t" : "u", dunkel = scheme == .dark
        let n = "\(vor)-\(foto.id)", k = "\(n)-\(dunkel ? "d" : "h")"
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Lage(name: n)
                Lage(name: n + "-hell").opacity(offen ? 0 : 1).animation(eine ? nil : .easeInOut(duration: 1.6), value: offen)
                ForEach(Array(masse.rollos.enumerated()), id: \.offset) { i, r in
                    Lage(name: "\(k)-rollo\(i)").frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY - (offen ? masse.weg : 0))
                        .animation(eine ? nil : .easeInOut(duration: 1.2), value: offen)
                }
            }
            .frame(width: masse.oeffnung.width, height: masse.oeffnung.height, alignment: .topLeading)
            .clipped()
            .offset(x: masse.oeffnung.minX, y: masse.oeffnung.minY)
            Lage(name: k + "-wand")
            Lage(name: k + "-zu").opacity(offen ? 0 : 1).animation(eine ? nil : .easeInOut(duration: 0.7), value: offen)
            Worte(name: foto.name, wann: foto.wann, offen: offen, groesse: groesse, dunkel: dunkel)
        }
        .frame(width: masse.box.width, height: masse.box.height, alignment: .topLeading)
        .clipped()
        .animation(eine ? .easeInOut(duration: 1.6) : nil, value: offen)
    }
}

/// Under the window: closed only when it was; open the place's name comes in and the date moves aside.
struct Worte: View {
    let name: String
    let wann: String
    let offen: Bool
    let groesse: String
    let dunkel: Bool

    var body: some View {
        let hoch = groesse == "x", gross = groesse == "l" ? 21.0 : hoch ? 38 : 16, klein = groesse == "l" ? 14.0 : hoch ? 16 : 12
        let tinte = dunkel ? Color(red: 0.945, green: 0.922, blue: 0.886) : Color(red: 0.227, green: 0.208, blue: 0.188)
        let leise = dunkel ? Color(red: 0.788, green: 0.769, blue: 0.741) : Color(red: 0.271, green: 0.247, blue: 0.224)
        let form = hoch ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: groesse == "l" ? 8 : 6))
        form {
            if offen || hoch {
                Text(verbatim: name)
                    .font(.system(size: gross, weight: .bold, design: .serif))
                    .foregroundStyle(tinte)
                    .opacity(offen ? 1 : 0)
                    .transition(.asymmetric(insertion: .opacity.animation(.easeInOut(duration: 0.55).delay(1)), removal: .opacity.animation(.easeInOut(duration: 0.22))))
                    .animation(offen ? .easeInOut(duration: 0.55).delay(1) : .easeInOut(duration: 0.22), value: offen)
            }
            Text(verbatim: wann)
                .font(.system(size: klein, weight: .medium))
                .foregroundStyle(offen ? leise : tinte)
        }
        .lineLimit(1)
        .animation(.easeInOut(duration: 0.55).delay(offen ? 0.5 : 0.22), value: offen)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, groesse == "l" ? 11 : hoch ? 20 : 6)
    }
}

/// Tinted and clear: iOS puts its own glass behind the widget; frame and shade are light on it, the photo keeps its colours.
struct FensterGlas: View {
    let foto: Foto
    let offen: Bool

    var body: some View {
        ZStack {
            weiss("zu").opacity(offen ? 0 : 1)
            farbig("zu").opacity(offen ? 0 : 1)
            weiss("auf").opacity(offen ? 1 : 0)
            farbig("auf").opacity(offen ? 1 : 0)
            VStack(spacing: 0) {
                if offen { Text(verbatim: foto.name).font(.system(size: 23, weight: .bold, design: .serif)) }
                Text(verbatim: foto.wann).font(.system(size: 14, weight: .medium))
            }
            .foregroundStyle(.white)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, offen ? 52 : 74)
        }
        .animation(.easeInOut(duration: 0.8), value: offen)
    }

    @ViewBuilder private func weiss(_ teil: String) -> some View { Lage(name: "a-\(foto.id)-\(teil)-weiss") }
    @ViewBuilder private func farbig(_ teil: String) -> some View {
        if let image = Ablage.lies("a-\(foto.id)-\(teil)") { Image(uiImage: image).resizable().widgetAccentedRenderingMode(.fullColor) }
    }
}
