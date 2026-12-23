import Foundation
import Testing
import AlbumistCore
import AlbumistTestSupport

/// The rings show the share they name (Fuchs' iPhone, 23.12.2026: 3,058 of 3,150 sorted, "97 %", and the ring looked closed).
/// What is seen is the arc and its two round ends.
@Suite("A ring shows the share it names")
struct RingArcTests {
    /// The rings of the app: line and circle of the settings' row, at the largest text, the sheet's ring, a step in "Details".
    static let rings: [(line: Double, circle: Double)] = [(6, 48), (10, 98), (10, 84), (10, 150), (3, 22)]

    @Test func theRoundEndsCountWithTheArc() {
        for ring in Self.rings {
            let end = RingArc.end(lineWidth: ring.line, diameter: ring.circle)
            for percent in 1...99 {
                let share = Double(percent) / 100
                let arc = RingArc(share: share, lineWidth: ring.line, diameter: ring.circle)
                // It starts at the top, and ends at the share, or as the smallest dot the two ends make.
                #expect(abs(arc.from - end) < 1e-9, "\(ring) \(percent) %")
                #expect(abs(arc.to + end - max(share, 2 * end + 0.0005)) < 1e-9, "\(ring) \(percent) %: seen to \(arc.to + end)")
                #expect(!arc.isFull)
            }
        }
    }

    /// 97 % has a gap one can see: drawn from 0 to the share its ends lay over each other.
    @Test func ninetySevenPercentIsNotClosed() {
        let circumference = Double.pi * 48
        let arc = RingArc(share: 0.97, lineWidth: 6, diameter: 48)
        let end = RingArc.end(lineWidth: 6, diameter: 48)
        #expect((1 - (arc.to + end)) * circumference > 4, "no gap")
        // As before: the arc from 0 to 0.97 with an end of 3 pt on both sides.
        #expect(0.97 * circumference + 6 > circumference, "the case this test is for")
    }

    @Test func onlyTheWholeIsClosed() {
        #expect(RingArc(share: 1, lineWidth: 6, diameter: 48).isFull)
        #expect(RingArc(share: 1.4, lineWidth: 6, diameter: 48).isFull)
        #expect(!RingArc(share: 0.99, lineWidth: 6, diameter: 48).isFull)
    }

    /// Nothing sorted: the dot at the top, as before; a ring not laid out yet or a value that is no number draws no more.
    @Test func nothingAndNonsenseAreADotAtMost() {
        for share in [0, -1, Double.nan, -Double.infinity] {
            let arc = RingArc(share: share, lineWidth: 6, diameter: 48)
            #expect(arc.from >= 0 && arc.to > arc.from && arc.to < 0.05, "\(share): \(arc)")
        }
        let flat = RingArc(share: 0.5, lineWidth: 6, diameter: 0)
        #expect(flat.from == 0 && flat.to == 0.5)
        let thick = RingArc(share: 0.5, lineWidth: 60, diameter: 5)
        #expect(thick.from >= 0 && thick.to > thick.from && thick.to <= 1)
    }

    /// Every ring of the app with round ends is drawn by this rule.
    @Test func noRingOfTheAppIsTrimmedByHand() throws {
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            #expect(!AppSource.code(try AppSource.read(path)).contains("Circle().trim("), "\(path)")
        }
        let theme = AppSource.code(try AppSource.read("App/Albumist/DesignSystem/Theme.swift"))
        let shape = try #require(AppSource.body(of: "struct RingShare: Shape", in: theme))
        #expect(shape.contains("RingArc(share: share, lineWidth: Double(lineWidth), diameter: Double(diameter))"), "\(shape)")
        for (path, ring) in [("App/Albumist/DesignSystem/Theme.swift", "struct ProgressRing"),
                             ("App/Albumist/Views/Start/RingCard.swift", "struct SortedRing"),
                             ("App/Albumist/Views/AnalysisProgressCard.swift", "struct AnalysisDetailsSheet")] {
            let body = try #require(AppSource.body(of: ring, in: AppSource.code(try AppSource.read(path))), "\(ring)")
            #expect(body.contains("RingShare(share:"), "\(ring): \(body)")
        }
    }
}
