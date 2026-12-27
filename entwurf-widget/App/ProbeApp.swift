import SwiftUI
import UIKit
import WidgetKit

@main
struct ProbeApp: App {
    var body: some Scene {
        WindowGroup { Haupt() }
    }
}

/// The trip's page, rebuilt for the recording only; Albumist's own is in the app.
struct Haupt: View {
    @State private var bild: Bild?
    @State private var gross = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            if let bild { Reise(bild: bild, gross: gross).id(bild.id) }
        }
        .onOpenURL { url in
            let probe = Probe.lies(), id = url.lastPathComponent
            guard let found = probe.bilder[id] else { return }
            var none = Transaction()
            none.disablesAnimations = true
            withTransaction(none) { bild = found; gross = true }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(420))
                withAnimation(.smooth(duration: 0.75)) { gross = false }
            }
        }
        .onAppear { WidgetCenter.shared.reloadAllTimelines(); Schrift.zeichne() }
        .onChange(of: phase) { _, new in if new == .background { bild = nil } }
    }
}

struct Reise: View {
    let bild: Bild
    let gross: Bool
    private let tage: [(String, [String])] = [("Freitag, 11. September", ["morgen", "strasse", "huegel"]),
                                               ("Samstag, 12. September", ["siena", "gasse", "dom"]),
                                               ("Sonntag, 13. September", ["arno", "bruecke", "nacht"])]

    var body: some View {
        GeometryReader { space in
            let whole = CGSize(width: space.size.width, height: space.size.height + space.safeAreaInsets.top + space.safeAreaInsets.bottom)
            let high = gross ? whole.height : 470.0
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    kopf(whole.width, high)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: "\(bild.name)").font(.system(size: 34, weight: .bold))
                        Text(verbatim: "\(bild.wann) · 9 Tage · 312 Fotos").font(.system(size: 15)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 18)
                    ForEach(tage, id: \.0) { tag in
                        HStack {
                            Text(verbatim: tag.0).font(.system(size: 17, weight: .semibold))
                            Spacer()
                            Text(verbatim: "\(tag.1.count * 11) Fotos").font(.system(size: 14)).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 8)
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
            .scrollDisabled(gross)
            .ignoresSafeArea()
        }
    }

    private func kopf(_ wide: CGFloat, _ high: CGFloat) -> some View {
        Color.clear
            .frame(width: wide, height: high)
            .overlay { Image(uiImage: Foto.bild(bild.id, wide: 1206)).resizable().scaledToFill() }
            .clipped()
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
