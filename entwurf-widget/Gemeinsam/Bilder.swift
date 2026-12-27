import SwiftUI
import UIKit
import WidgetKit

/// Where a photo and the place's name lie in a widget of one size. All in shares of the widget, `size` in points.
struct Lage: Codable, Hashable {
    /// Which part of the photo: 0 left or top, 1 right or bottom, and how much larger than needed to fill.
    var x = 0.5, y = 0.5, k = 1.0
    /// The name: its middle, the line its capitals stand on, and its size.
    var nx = 0.5, ny = 0.3, size = 40.0
    /// How much darker the sky is behind it.
    var dark = 0.0
    /// No sky, nothing in front of it: the name stands at the lower left, over the small line.
    var unten: Bool?
}

struct Bild: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var wann: String
    var uhr: String
    /// width / height
    var form: Double
    /// Something stands in front of the name.
    var vorn: Bool
    var hell: Bool?
    var lage: [String: Lage]
    /// The print of the tinted and the clear look.
    var abzug: [String: Lage]?

    /// The small line, shorter and shorter where the user's text size leaves no room.
    var zeilen: [String] {
        let jahr = String(wann.suffix(4)), monat = String(wann.dropLast(5)), kurz = monat.count > 4 ? monat.prefix(monat == "September" ? 4 : 3) + "." : monat[...]
        return ["\(wann) · \(uhr) Uhr", "\(kurz) \(jahr) · \(uhr)", "\(jahr) · \(uhr)", jahr]
    }
}

struct Probe: Codable {
    var bilder: [String: Bild]
    /// Which photos, one after the other, and for how many seconds each; one alone stays.
    var folge: [String]
    var schritt: Double

    static let ordner = "/tmp/probe/"

    static func lies() -> Probe {
        let paths = [ordner + "probe.json", Bundle.main.path(forResource: "probe", ofType: "json", inDirectory: "Fotos") ?? ""]
        for path in paths {
            if let data = FileManager.default.contents(atPath: path), let probe = try? JSONDecoder().decode(Probe.self, from: data) { return probe }
        }
        return Probe(bilder: [:], folge: [], schritt: 8)
    }

    /// The photo at a moment: the steps lie on the clock itself, so whoever records knows which one is on.
    func bild(_ date: Date) -> Bild? {
        guard !folge.isEmpty else { return nil }
        let index = Int((date.timeIntervalSince1970 / schritt).rounded(.down)) % folge.count
        return bilder[folge[index]]
    }
}

enum Foto {
    static func bild(_ name: String, wide: CGFloat) -> UIImage {
        for ending in ["webp", "png", "jpg"] {
            for path in [Probe.ordner + "Fotos/\(name).\(ending)", Bundle.main.path(forResource: name, ofType: ending, inDirectory: "Fotos") ?? ""] {
                guard let image = UIImage(contentsOfFile: path) else { continue }
                let pixels = min(wide, image.size.width * image.scale), high = pixels * image.size.height / image.size.width
                return image.preparingThumbnail(of: CGSize(width: pixels, height: high)) ?? image
            }
        }
        return UIImage()
    }
}

extension View {
    /// The look of the film's place names (`FilmLargeNameView`).
    func filmName(_ size: Double) -> some View {
        font(.system(size: size, weight: .bold, design: .serif))
            .foregroundStyle(Color(red: 1, green: 0.95, blue: 0.88))
            .lineLimit(1)
            .fixedSize()
    }
}
