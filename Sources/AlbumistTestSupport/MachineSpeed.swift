import Foundation

/// How long this machine takes for a fixed piece of work like the app's (photos looked up by id, grouped by place and put in order),
/// without a line of the app's code: a slower app never changes it, a slower machine does.
///
/// GitHub gives its Linux jobs machines of two speeds. In 18 runs of CI (27. and 28.12.2026) the first analysis of the load test took
/// 9.5 to 10.3 s on the one and 13.7 to 15.8 s on the other, the early suggestions 2.7 to 3.3 s and 3.7 to 5.1 s, whatever had
/// changed in the app (BEFUNDE Z739). A limit set at the speed of the first says nothing on the second.
public enum MachineSpeed {
    /// The best of nine rounds: what else runs on the machine only ever makes a round longer.
    public static let measured: Duration = (0..<9).map { _ in ContinuousClock().measure { blackHole = work() } }.min() ?? .zero

    /// `measured` on GitHub's fast Linux runners: 35.1 and 35.6 ms in the first two runs of CI that measured it (52358073517, 52357157423),
    /// whose first analysis took 10.1 and 10.4 s. For the 10 s the limits were set at that is a little less.
    public static let fastLinux: Duration = .milliseconds(34)

    /// Kept, so that no compiler leaves the work out.
    nonisolated(unsafe) private static var blackHole = 0

    static func work(photos count: Int = 20_000) -> Int {
        var state: UInt64 = 42
        func next(_ below: UInt64) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 24) % below)
        }
        let photos = (0..<count).map { (id: "asset-\($0)-\(next(1_000))", time: next(400_000_000), cell: next(2_000)) }
        let byID = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0.cell) }), byCell = Dictionary(grouping: photos, by: \.cell)
        return photos.sorted { $0.time < $1.time }.reduce(0) { $0 &+ (byID[$1.id] ?? 0) &+ (byCell[$1.cell]?.count ?? 0) }
    }
}
