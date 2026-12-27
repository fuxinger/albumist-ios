import SwiftUI
import UIKit
import WidgetKit

@main
struct ProbeApp: App {
    var body: some Scene {
        WindowGroup { Haupt() }
    }
}

/// The trip's page, rebuilt for the recording only, with the measures of Albumist's own (screenshots of the real app, 24.12.2026).
struct Haupt: View {
    @State private var bild: Bild?
    /// The photo of the widget still fills the screen.
    @State private var gross = false
    /// The page's own words are there.
    @State private var da = true
    @Environment(\.scenePhase) private var phase

    var body: some View {
        GeometryReader { space in
            let whole = space.size, top = Self.oben
            ZStack(alignment: .top) {
                Color(uiColor: .systemBackground)
                if let bild {
                    NavigationStack { Reise(bild: bild).toolbar { knoepfe } }.opacity(da ? 1 : 0)
                    if gross || !da {
                        Image(uiImage: Foto.bild(bild.id, wide: 1206)).resizable().scaledToFill()
                            .frame(width: whole.width, height: gross ? whole.height : Reise.hoch(whole.width)).clipped()
                            .offset(y: gross ? 0 : top + Reise.leiste)
                    }
                }
            }
            .frame(width: whole.width, height: whole.height)
        }
        .ignoresSafeArea()
        .onOpenURL { url in
            let probe = Probe.lies()
            guard let found = probe.bilder[url.lastPathComponent] else { return }
            var none = Transaction()
            none.disablesAnimations = true
            withTransaction(none) { bild = found; gross = true; da = false }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(480))
                withAnimation(.smooth(duration: 0.7)) { gross = false }
                try? await Task.sleep(for: .milliseconds(420))
                withAnimation(.easeOut(duration: 0.35)) { da = true }
            }
        }
        .onAppear { WidgetCenter.shared.reloadAllTimelines(); Schrift.zeichne() }
        .onChange(of: phase) { _, new in if new == .background { bild = nil } }
    }

    private static var oben: CGFloat {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets.top }.first ?? 62
    }

    @ToolbarContentBuilder private var knoepfe: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { Button("Zurück", systemImage: "chevron.left") {} }
        ToolbarItem(placement: .topBarTrailing) { Button("Auswählen") {} }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) { Button("Mehr", systemImage: "ellipsis") {} }
    }
}

struct Reise: View {
    /// The bar under the clock, and the photo's height below it: five to four, as in the app.
    static let leiste: CGFloat = 54
    static func hoch(_ wide: CGFloat) -> CGFloat { wide * 0.8 }
    let bild: Bild
    @Environment(\.colorScheme) private var scheme
    private let tage: [(String, [String])] = [("Freitag, 11. September", ["morgen", "strasse", "huegel"]),
                                              ("Samstag, 12. September", ["siena", "gasse", "dom"]),
                                              ("Sonntag, 13. September", ["arno", "bruecke", "nacht"])]

    var body: some View {
        GeometryReader { space in
            let wide = space.size.width
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(width: wide, height: Self.hoch(wide))
                        .overlay { Image(uiImage: Foto.bild(bild.id, wide: 1206)).resizable().scaledToFill() }
                        .clipped()
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: "\(bild.name) \(bild.wann.suffix(4))").font(.system(size: 28, weight: .bold))
                        Text(verbatim: "\(bild.wann.dropLast(5)) · 9 Tage · 312 Fotos").font(.system(size: 15)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 16)
                    ForEach(tage, id: \.0) { tag in
                        HStack {
                            Text(verbatim: tag.0).font(.system(size: 17, weight: .semibold))
                            Spacer()
                            Text(verbatim: "\(tag.1.count * 11) Fotos").font(.system(size: 15)).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        HStack(spacing: 2) {
                            ForEach(tag.1, id: \.self) { name in
                                Color.clear.aspectRatio(1, contentMode: .fit)
                                    .overlay { Image(uiImage: Foto.bild(name, wide: 420)).resizable().scaledToFill() }
                                    .clipped()
                            }
                        }
                        .padding(.bottom, 14)
                    }
                }
            }
            .background(alignment: .top) {
                // The photo's own light in the bar and behind the title.
                Image(uiImage: Foto.bild(bild.id, wide: 60)).resizable().frame(width: wide, height: 640).blur(radius: 60)
                    .opacity(scheme == .dark ? 0.45 : 0.3)
                    .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
                    .ignoresSafeArea()
            }
        }
    }
}

/// The names in the system's own serif, as pictures and with their measures, for laying the name out beforehand.
@MainActor
enum Schrift {
    static func zeichne() {
        let folder = Probe.ordner + "out/schrift/"
        guard !FileManager.default.fileExists(atPath: folder) else { return }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        var lines = ""
        for name in ["Toskana", "Dolomiten", "Kopenhagen", "Lissabon", "New York", "Island", "Meine Reisen"] {
            for size in [24.0, 28, 30, 33, 36, 40, 44, 50, 58, 64, 72, 80, 88] {
                let base = UIFont.systemFont(ofSize: size, weight: .bold)
                let font = base.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? base
                let text = name as NSString, box = text.size(withAttributes: [.font: font])
                let ends = (1...name.count).map { String(format: "%.2f", (String(name.prefix($0)) as NSString).size(withAttributes: [.font: font]).width) }
                lines += "\(name)\t\(size)\t\(box.width)\t\(font.capHeight)\t\(font.ascender)\t\(box.height)\t\(ends.joined(separator: " "))\n"
                guard [28.0, 33, 40, 58, 72, 88].contains(size) else { continue }
                let format = UIGraphicsImageRendererFormat()
                format.scale = 6
                format.opaque = false
                let image = UIGraphicsImageRenderer(size: CGSize(width: box.width + 8, height: box.height), format: format).image { _ in
                    text.draw(at: CGPoint(x: 4, y: 0), withAttributes: [.font: font, .foregroundColor: UIColor.white])
                }
                try? image.pngData()?.write(to: URL(fileURLWithPath: folder + "\(name)-\(Int(size)).png"))
            }
        }
        try? lines.write(toFile: folder + "masse.tsv", atomically: true, encoding: .utf8)
    }
}
