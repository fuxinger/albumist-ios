import Foundation
import Testing
@testable import AlbumistCore

/// A195: where the journey's parts stand on the screen, the rolling year, the words while reading, and when it comes.
@Suite("Journey: screen, year, reading and occasion")
struct JourneyScreenTests {
    static let pro = JourneyLayout(width: 402, height: 874, top: 62, bottom: 34)
    static let e17 = JourneyLayout(width: 390, height: 844, top: 47, bottom: 34)
    static let se = JourneyLayout(width: 375, height: 667, top: 20, bottom: 0)

    /// The numbers of the accepted draft, to a few points.
    @Test func asInTheDraft() {
        #expect(abs(Self.pro.frontWidth - 304) < 1 && abs(Self.pro.middleY - 312) < 3)
        #expect(abs(Self.se.frontWidth - 236) < 1 && abs(Self.se.middleY - 222) < 3)
        #expect(abs(874 - Self.pro.lineY - 150) < 1 && abs(667 - Self.se.lineY - 124) < 1)
        #expect(abs(Self.pro.ringY - 344) < 1 && abs(Self.se.ringY - 232) < 1)
        #expect(Self.pro.frame(0, isWide: true).width == 366)
        #expect(abs(Self.pro.fog[0].at * 874 - 446) < 1 && Self.pro.fog.last?.at == 1)
        #expect(abs(Self.pro.frame(1, isWide: false).width - 168) < 1)
    }

    @Test(arguments: [pro, e17, se])
    func nothingCoversTheOther(_ layout: JourneyLayout) {
        // The photo ends above the year, the year above the line, the line above the foot.
        let wordsTop = layout.wordsBottom - layout.digitHeight - 28
        #expect(layout.middleY + layout.frontHeight / 2 < wordsTop)
        #expect(layout.middleY - layout.frontHeight / 2 >= layout.top + 40)
        #expect(layout.wordsBottom < layout.lineY - 20)
        #expect(layout.lineY + 40 < layout.height - layout.footBottom - layout.foot)
        // The ring fits beside the edges.
        #expect(layout.width / 2 - layout.ringFree >= 24)
        #expect(layout.frame(0, isWide: true).height < layout.frontHeight)
    }

    /// With the largest type the foot is high: line and year move up, and the year stays on the screen.
    @Test(arguments: [110.0, 150, 190])
    func theFootGrows(_ foot: Double) {
        for base in [Self.pro, Self.se] {
            var layout = base
            (layout.foot, layout.isLargest) = (foot, true)
            #expect(layout.lineY < base.lineY)
            #expect(layout.lineY + 40 < layout.height - layout.footBottom - foot)
            #expect(layout.wordsBottom - layout.digitHeight - 60 > layout.top + 46)
            // The year and its places stand on the dark, not on the photo (Mac run 51534554865: they stood on the bare photo).
            let fog = layout.fog
            #expect(fog[1].opacity >= 0.72 && fog[1].at * layout.height <= layout.wordsTop + 1e-9)
            #expect(layout.wordsTop > layout.top && zip(fog, fog.dropFirst()).allSatisfy { $0.at < $1.at })
            // The number and its words end above the foot.
            #expect(layout.ringY + layout.readingHeight / 2 <= layout.height - layout.footBottom - foot - 16 + 1e-9)
            #expect(layout.ringY - layout.readingHeight / 2 >= layout.top)
        }
    }

    @Test func theYearRolls() {
        #expect(JourneyDigits(year: 2017).digits.map(\.shown) == [2, 0, 1, 7])
        #expect(JourneyDigits(year: 2017).digits.allSatisfy { $0.rolled == 0 })
        // Half way from 2019 to 2020: the ones and the tens roll, the others stand.
        let half = JourneyDigits(year: 2019.5).digits
        #expect(half.map(\.shown) == [2, 0, 1, 9] && half.map(\.next) == [3, 1, 2, 0])
        #expect(half[0].rolled == 0 && half[1].rolled == 0)
        #expect(abs(half[2].rolled - 0.5) < 1e-6 && abs(half[3].rolled - 0.5) < 1e-6)
        // From 2020 on only the ones.
        #expect(JourneyDigits(year: 2020.5).digits.map { $0.rolled > 0 } == [false, false, false, true])
        // Into a new century everything but the first digit; without motion it changes at once.
        #expect(JourneyDigits(year: 1999.5).digits.allSatisfy { abs($0.rolled - 0.5) < 1e-6 })
        #expect(JourneyDigits(year: 2019.6, still: true).digits.map(\.shown) == [2, 0, 2, 0])
        #expect(JourneyDigits(year: 2019.6, still: true).digits.allSatisfy { $0.rolled == 0 })
    }

    /// It never jumps: each picture of a flight is close to the one before.
    @Test func theYearRollsWithoutAJump() {
        func height(_ digits: JourneyDigits) -> [Double] { digits.digits.map { Double($0.shown) + $0.rolled } }
        var last = height(JourneyDigits(year: 2008))
        for step in 1...4_000 {
            let now = height(JourneyDigits(year: 2008 + Double(step) / 250))
            for (a, b) in zip(last, now) {
                let way = abs(a - b)
                #expect(min(way, 10 - way) < 0.05)
            }
            last = now
        }
    }

    @Test func theTimeLeftOnlyFalls() {
        var reading = JourneyReading()
        #expect(reading.said == nil)
        reading.report(read: 0, of: 0, seconds: 1)
        #expect(reading.said == nil)
        // 24,816 photos: about 108 s by the usual figures.
        reading.report(read: 0, of: 24_816, seconds: 0)
        #expect(reading.said == .minutes(2))
        // A slow iPhone does not make it go up again.
        reading.report(read: 1_000, of: 24_816, seconds: 10)
        #expect(reading.said == .minutes(2))
        reading.report(read: 20_000, of: 24_816, seconds: 60)
        #expect(reading.said == .minutes(1))
        reading.report(read: 24_816, of: 24_816, seconds: 75)
        #expect(reading.said == .soon)
        reading.report(read: 0, of: 24_816, seconds: 80)
        #expect(reading.said == .soon)
        var small = JourneyReading()
        small.report(read: 0, of: 900, seconds: 0)
        #expect(small.said == .soon)
    }

    @Test func itComesOnce() {
        #expect(JourneyOccasion(kept: nil, analysedBefore: false) == .owed)
        // Analysed before this version: it does not come over an app one already knows, but from the settings.
        #expect(JourneyOccasion(kept: nil, analysedBefore: true) == .spent)
        #expect(JourneyOccasion(kept: "shown", analysedBefore: false) == .shown)
        #expect(JourneyOccasion(kept: "something else", analysedBefore: false) == .owed)
        let owed = JourneyOccasion.owed
        #expect(owed.comes(firstAnalysis: true, wholeLibrary: true, subjects: true, onScreen: true))
        #expect(!owed.comes(firstAnalysis: false, wholeLibrary: true, subjects: true, onScreen: true))
        #expect(!owed.comes(firstAnalysis: true, wholeLibrary: false, subjects: true, onScreen: true))
        #expect(!owed.comes(firstAnalysis: true, wholeLibrary: true, subjects: false, onScreen: true))
        #expect(!owed.comes(firstAnalysis: true, wholeLibrary: true, subjects: true, onScreen: false))
        #expect(!JourneyOccasion.shown.comes(firstAnalysis: true, wholeLibrary: true, subjects: true, onScreen: true))
        #expect(!JourneyOccasion.spent.comes(firstAnalysis: true, wholeLibrary: true, subjects: true, onScreen: true))
    }
}
