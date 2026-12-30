import Foundation
import ImageIO

// What Apple's reader says about photos, as `OwnWorldLandings` asks it: properties a.jpg b.jpg … Red where the tilt or the lens is missing.
// The proof asks this first: run 52802214528 (30.12.2026) said so only after 19 minutes, out of the app.

var complete = true
for path in CommandLine.arguments.dropFirst() {
    let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)
    let all = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [String: Any] } ?? [:]
    let camera = all["{Exif}"] as? [String: Any] ?? [:], apple = all["{MakerApple}"] as? [String: Any]
    let held = (apple?["8"] as? [Any])?.compactMap { ($0 as? NSNumber)?.doubleValue }, lens = camera["FocalLenIn35mmFilm"] as? NSNumber
    let size = "\(all["PixelWidth"] ?? "-")x\(all["PixelHeight"] ?? "-"), said \(camera["PixelXDimension"] ?? "-")x\(camera["PixelYDimension"] ?? "-")"
    let note = apple.map { $0.keys.sorted().joined(separator: " ") } ?? "none"
    print("LANDEN_PROPERTIES \((path as NSString).lastPathComponent) held=\(held.map { "\($0)" } ?? "-") lens=\(lens.map { "\($0)" } ?? "-")",
          "size=\(size) note=\(note)")
    if held?.count != 3 || lens == nil { complete = false }
}
exit(complete ? 0 : 1)
