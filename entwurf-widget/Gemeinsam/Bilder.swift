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
    /// How dark the ground under the small line is: white on it at least 4.5 to 1.
    var fuss: Double?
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
    /// While `folge` holds one photo only: which one each size shows ("s2": the second small widget).
    var fest: [String: String]?

    static let ordner = "/tmp/probe/"

    static func lies() -> Probe {
        let paths = [ordner + "probe.json", Bundle.main.path(forResource: "probe", ofType: "json", inDirectory: "Fotos") ?? ""]
        for path in paths {
            if let data = FileManager.default.contents(atPath: path), let probe = try? JSONDecoder().decode(Probe.self, from: data) { return probe }
        }
        return Probe(bilder: [:], folge: [], schritt: 8)
    }

    /// The photo at a moment: the steps lie on the clock itself, so whoever records knows which one is on.
    func bild(_ date: Date, _ size: String) -> Bild? {
        guard !folge.isEmpty else { return nil }
        if folge.count == 1, let id = fest?[size] ?? fest?[String(size.prefix(1))] { return bilder[id] }
        let index = Int((date.timeIntervalSince1970 / schritt).rounded(.down)) % folge.count
        return bilder[folge[index]]
    }
}

enum Foto {
    private nonisolated(unsafe) static let kept = NSCache<NSString, UIImage>()

    private static func lies(_ name: String) -> UIImage? {
        for ending in ["webp", "png", "jpg"] {
            for path in [Probe.ordner + "Fotos/\(name).\(ending)", Bundle.main.path(forResource: name, ofType: ending, inDirectory: "Fotos") ?? ""] {
                if let image = UIImage(contentsOfFile: path) { return image }
            }
        }
        return nil
    }

    static func bild(_ name: String, wide: CGFloat) -> UIImage {
        guard let image = lies(name) else { return UIImage() }
        let pixels = min(wide, image.size.width * image.scale), high = pixels * image.size.height / image.size.width
        return image.preparingThumbnail(of: CGSize(width: pixels, height: high)) ?? image
    }

    /// Only the part a widget shows, at three pixels per point: `photo` and `part` in the widget's points. A whole photo is over
    /// WidgetKit's limit for a picture's area.
    static func teil(_ name: String, photo: CGRect, part: CGRect) -> UIImage {
        let key = "\(name) \(photo) \(part)" as NSString
        if let old = kept.object(forKey: key) { return old }
        guard let image = lies(name), part.width > 0, part.height > 0 else { return UIImage() }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let made = UIGraphicsImageRenderer(size: part.size, format: format).image { context in
            context.cgContext.interpolationQuality = .high
            image.draw(in: photo.offsetBy(dx: -part.minX, dy: -part.minY))
        }
        kept.setObject(made, forKey: key)
        return made
    }
}

extension Lage {
    /// Where the whole photo lies when it fills `box`.
    func photo(_ form: Double, in box: CGRect) -> CGRect {
        let high = max(box.width / CGFloat(form), box.height) * CGFloat(k), wide = high * CGFloat(form)
        return CGRect(x: box.minX - (wide - box.width) * CGFloat(x), y: box.minY - (high - box.height) * CGFloat(y), width: wide, height: high)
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
