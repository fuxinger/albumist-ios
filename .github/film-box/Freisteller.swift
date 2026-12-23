import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

// Freisteller <Ausgabeordner> <Foto …>: cuts the subject out of each sample photo as the iPhone does it
// (`VNGenerateForegroundInstanceMaskRequest`), on the Mac itself: Apple says this request does not run in the simulator
// (developer.apple.com/forums/thread/764948). It writes <name>.png (grey: how much of the point belongs to a subject) and, with
// several subjects, one picture for each. The film box's recordings read them beside the photos (`FilmProofTests.photo`).

func write(_ mask: CVPixelBuffer, to url: URL) -> Double {
    CVPixelBufferLockBaseAddress(mask, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
    let width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask), row = CVPixelBufferGetBytesPerRow(mask)
    guard CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent32Float, let base = CVPixelBufferGetBaseAddress(mask) else { return -1 }
    var bytes = [UInt8](repeating: 0, count: width * height), sum = 0.0
    for y in 0..<height {
        let line = base.advanced(by: y * row).assumingMemoryBound(to: Float.self)
        for x in 0..<width {
            let share = min(max(line[x], 0), 1)
            bytes[y * width + x] = UInt8((share * 255).rounded())
            sum += Double(share)
        }
    }
    guard let provider = CGDataProvider(data: Data(bytes) as CFData),
          let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                              bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider, decode: nil, shouldInterpolate: false,
                              intent: .defaultIntent),
          let out = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return -1 }
    CGImageDestinationAddImage(out, image, nil)
    return CGImageDestinationFinalize(out) ? sum / Double(width * height) : -1
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 2 else {
    print("Freisteller <Ausgabeordner> <Foto …>")
    exit(2)
}
let folder = URL(fileURLWithPath: arguments[0], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for path in arguments.dropFirst() {
    let url = URL(fileURLWithPath: path), name = url.deletingPathExtension().lastPathComponent, began = Date()
    let handler = VNImageRequestHandler(url: url), request = VNGenerateForegroundInstanceMaskRequest()
    do {
        try handler.perform([request])
        guard let found = request.results?.first, !found.allInstances.isEmpty else {
            print("CUTOUT \(name) subjects=0 ms=\(Int(Date().timeIntervalSince(began) * 1_000))")
            continue
        }
        let all = try found.generateScaledMaskForImage(forInstances: found.allInstances, from: handler)
        let share = write(all, to: folder.appendingPathComponent("\(name).png"))
        var parts: [String] = []
        if found.allInstances.count > 1 {
            for instance in found.allInstances.prefix(6) {
                let one = try found.generateScaledMaskForImage(forInstances: IndexSet(integer: instance), from: handler)
                parts.append(String(format: "%.3f", write(one, to: folder.appendingPathComponent("\(name)-\(instance).png"))))
            }
        }
        print("CUTOUT \(name) subjects=\(found.allInstances.count) share=\(String(format: "%.3f", share)) parts=\(parts.joined(separator: ",")) "
              + "ms=\(Int(Date().timeIntervalSince(began) * 1_000))")
    } catch {
        print("CUTOUT \(name) error=\(error)")
    }
}
