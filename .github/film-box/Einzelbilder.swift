import AVFoundation
import CoreVideo
import Foundation

// Einzelbilder <recording>: one line for each picture of a recording of the film box, for `stage_frames.py`: its time, the number in the film
// clock's strip (`FilmClockStrip`; "-" when it cannot be read), and the picture itself, grey, 36 points wide and 78 high, as hexadecimal numbers.
// The strip's row is left out. The sample photos are free ones; the lines stay on the Mac.

struct Picture {
    static let wide = 36, tall = 78, left = 30, side = 6, bits = 18
    let base: UnsafePointer<UInt8>
    let width: Int, height: Int, row: Int

    func grey(_ x: Int, _ y: Int) -> Int {
        let at = base + y * row + x * 4
        return (Int(at[0]) * 29 + Int(at[1]) * 150 + Int(at[2]) * 77) >> 8
    }

    /// The strip's squares are six points wide, from the thirtieth on, at the screen's upper edge.
    var number: Double? {
        let scale = width >= 1_000 ? 3 : 2
        let white = (0..<(Self.bits + 4)).map { grey((Self.left + $0 * Self.side + Self.side / 2) * scale, Self.side / 2 * scale) > 127 }
        guard white[0], !white[1], white[Self.bits + 3] else { return nil }
        let data = white[2..<(Self.bits + 2)]
        guard (data.filter { $0 }.count % 2 == 1) == white[Self.bits + 2] else { return nil }
        return Double(data.reduce(0) { $0 << 1 | ($1 ? 1 : 0) }) / 1_000 - 100
    }

    var small: String {
        let top = 60 * (width >= 1_000 ? 3 : 2)
        var line = ""
        for y in 0..<Self.tall {
            let rows = (top + y * (height - top) / Self.tall)..<(top + (y + 1) * (height - top) / Self.tall)
            for x in 0..<Self.wide {
                let columns = (x * width / Self.wide)..<((x + 1) * width / Self.wide)
                var sum = 0, count = 0
                for v in stride(from: rows.lowerBound, to: rows.upperBound, by: 4) {
                    for u in stride(from: columns.lowerBound, to: columns.upperBound, by: 4) { (sum, count) = (sum + grey(u, v), count + 1) }
                }
                line += String(format: "%02x", count == 0 ? 0 : sum / count)
            }
        }
        return line
    }
}

guard CommandLine.arguments.count == 2 else {
    print("Einzelbilder <recording>")
    exit(2)
}
let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
guard let track = try await asset.loadTracks(withMediaType: .video).first else {
    FileHandle.standardError.write(Data("no pictures in the recording\n".utf8))
    exit(1)
}
let reader = try AVAssetReader(asset: asset)
let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
output.alwaysCopiesSampleData = false
reader.add(output)
reader.startReading()
var count = 0
while let sample = output.copyNextSampleBuffer() {
    guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
    count += 1
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    if let base = CVPixelBufferGetBaseAddress(buffer) {
        let picture = Picture(base: base.assumingMemoryBound(to: UInt8.self), width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                              row: CVPixelBufferGetBytesPerRow(buffer))
        let time = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample)), number = picture.number
        print(String(format: "%.4f", time), number.map { String(format: "%.3f", $0) } ?? "-", picture.small)
    }
    CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
}
// A Mac without a video decoder of its own stopped in between (run 51472150502, 24.12.2026). `stage_frames.py` decides whether every way is
// there up to its end; what is missing is red there.
if reader.status != .completed {
    FileHandle.standardError.write(Data("the recording could not be read to its end: \(count) pictures, \(String(describing: reader.error))\n".utf8))
}
