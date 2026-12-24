import Foundation

/// A photo's description in numbers as Apple's Vision makes it (`GenerateImageFeaturePrintRequest`, revision 2), and how far apart two are.
///
/// The distance is the one `AlikePhotos.distance` was measured with on 1,365 pairs of real photos (A180): the straight line between the
/// two rows of numbers, 0 for the same picture, around 1.1 for two that have nothing in common. Reckoned here, it is the same on every
/// iOS and is tested without a Mac. In the iPhone simulator Vision gives every picture the same print (Mac proof 51539632737,
/// 24.12.2026, Z543), so only a Mac itself (`PhotoPrintVisionTests`) or an iPhone can say what a print tells of a picture.
public struct PhotoPrint: Hashable, Sendable {
    /// So many numbers has a print of revision 2.
    public static let length = 768

    /// Of length 1 together, as Vision hands them out.
    private let numbers: [Float]

    /// `data`: the print as Vision hands it out. `nil` for anything else than what was measured: such a photo is alike none and stays.
    public init?(_ data: Data) {
        guard data.count == Self.length * MemoryLayout<Float>.size else { return nil }
        self.init(numbers: data.withUnsafeBytes { bytes in
            (0..<Self.length).map { bytes.loadUnaligned(fromByteOffset: $0 * MemoryLayout<Float>.size, as: Float.self) }
        })
    }

    init?(numbers: [Float]) {
        let length = numbers.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard length.isFinite, length > 0 else { return nil }
        self.numbers = numbers.map { $0 / length }
    }

    public func distance(to other: PhotoPrint) -> Double {
        Double(zip(numbers, other.numbers).reduce(Float(0)) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }.squareRoot())
    }
}
