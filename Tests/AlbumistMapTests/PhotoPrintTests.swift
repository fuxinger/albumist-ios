import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

/// The distance the limit of `AlikePhotos` was measured with (A180). The app took Apple's own number for it, which means something else
/// (Mac proof 51533661469: five different motifs were one, Z542).
@Suite("Photo print")
struct PhotoPrintTests {
    /// A print that lies `far` from `straight`, both of length 1: two sides of 1 with an angle between them.
    private static func numbers(_ far: Double = 0, times: Float = 1) -> [Float] {
        let angle = 2 * asin(far / 2)
        var numbers = [Float](repeating: 0, count: PhotoPrint.length)
        numbers[3] = Float(cos(angle)) * times
        numbers[700] = Float(sin(angle)) * times
        return numbers
    }

    private static func data(_ numbers: [Float]) -> Data { numbers.withUnsafeBytes { Data($0) } }

    @Test("The straight line between two prints: 0 for the same, 1.41 at a right angle, 2 for the opposite",
          arguments: [0, 0.2, 0.39, 0.41, 1.1, 2.0.squareRoot(), 2])
    func distance(_ far: Double) throws {
        let straight = try #require(PhotoPrint(Self.data(Self.numbers()))), other = try #require(PhotoPrint(Self.data(Self.numbers(far))))
        #expect(abs(straight.distance(to: other) - far) < 0.001)
        #expect(straight.distance(to: other) == other.distance(to: straight))
    }

    @Test("Prints of another length together lie where they pointed")
    func length() throws {
        let short = try #require(PhotoPrint(Self.data(Self.numbers()))), long = try #require(PhotoPrint(Self.data(Self.numbers(0.39, times: 40))))
        #expect(abs(short.distance(to: long) - 0.39) < 0.001)
    }

    @Test("Whatever was not measured is no print: another length, all zeros, no number")
    func noPrint() {
        #expect(PhotoPrint(Data()) == nil)
        #expect(PhotoPrint(Self.data([Float](repeating: 0.1, count: 2_048))) == nil, "as revision 1 hands out")
        #expect(PhotoPrint(Self.data(Self.numbers()).dropLast()) == nil)
        #expect(PhotoPrint(Self.data([Float](repeating: 0, count: PhotoPrint.length))) == nil)
        #expect(PhotoPrint(Self.data([Float](repeating: .nan, count: PhotoPrint.length))) == nil)
        #expect(PhotoPrint(Self.data([Float](repeating: .infinity, count: PhotoPrint.length))) == nil)
    }

    @Test("Data that begins in the middle of other data is read all the same")
    func slice() throws {
        let whole = Data([7]) + Self.data(Self.numbers(0.3))
        let print = try #require(PhotoPrint(whole.dropFirst()))
        #expect(try abs(#require(PhotoPrint(Self.data(Self.numbers()))).distance(to: print) - 0.3) < 0.001)
    }

    @Test("Three tries of one motif and two other motifs within a minute: the film shows three photos, one of each motif")
    func differentMotifsStay() async {
        // As far apart as measured: tries of one motif up to 0.4, two motifs about 1.1 (the median of 200,000 pairs of real photos).
        func motif(_ place: Int, _ away: Float) -> PhotoPrint? {
            var numbers = [Float](repeating: 0, count: PhotoPrint.length)
            numbers[place] = 1
            numbers[767] = 0.6
            numbers[766] = away
            return PhotoPrint(numbers: numbers)
        }
        let prints = ["a0": motif(0, 0), "a1": motif(0, 0.2), "a2": motif(0, 0.4), "b": motif(1, 0), "c": motif(2, 0)].compactMapValues { $0 }
        let ids: [AssetID] = ["a0", "b", "a1", "c", "a2"], start = AlikePhotosTests.start
        let found = await AlikePhotos.leftOut(
            pool: ids, taken: { id in ids.firstIndex(of: id).map { start.addingTimeInterval(Double($0) * 10) } },
            shown: { left in ids.filter { !left.contains($0) } },
            prints: { ids in Dictionary(uniqueKeysWithValues: ids.compactMap { id in prints[id.rawValue].map { (id, $0) } }) },
            apart: { $0.distance(to: $1) }
        )
        #expect(found.leftOut == ["a1", "a2"] && found.missing == 0)
        #expect(found.pairs.last ?? 0 > 0 && found.pairs[0] + found.pairs[1] == found.leftOut.count)
    }
}
