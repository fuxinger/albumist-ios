import Foundation

// MARK: - Where someone without a home lived (Z360)

extension HabitualArea {
    /// Two months: „monatelang an einem Ort“. A shorter stop of a life on the road is part of the journey.
    static let livedDays = 60

    /// Where the user lived all the same who said „Kein Zuhause“, and when.
    struct Lived: Sendable {
        fileprivate var spans: [Int: [ClosedRange<Date>]] = [:]
        /// `HabitualArea.movedOn` for them: from one place they lived at to the next.
        fileprivate(set) var movedOn: [Date] = []
    }

    /// Life in a camper without a fixed home is one trip (Fuchs 22.12.2026, E30-106 rule 1), but the place with the most
    /// days on it was habitual all the same: 16 of 40 days in Granada were on no trip (BEFUNDE Z360). Everyday life at one
    /// address, by someone who only keeps it to themselves, must not become one long trip either. What tells them apart is
    /// the time at the place: at least half of the months around (`windowDays` on each side), and `livedDays` of them. A
    /// photo day stands for the time to the middle of the way to the next one, so few photos at home weigh as much as many
    /// on a journey. Around such a time the place counts as far as the window reaches, wherever it is habitual then.
    func lived() -> Lived {
        let time = days.indices.map { i -> Double in
            let before = i > 0 ? Double(days[i].number - days[i - 1].number) / 2 : 0.5
            let after = i + 1 < days.count ? Double(days[i + 1].number - days[i].number) / 2 : 0.5
            return before + after
        }
        var result = Lived()
        let window = Double(windowDays) * 86_400
        var lo = 0, hi = 0, total = 0.0
        var perPlace: [Int: Double] = [:]
        for d in days {
            while hi < days.count, days[hi].day <= d.day.addingTimeInterval(window) {
                total += time[hi]
                perPlace[days[hi].place, default: 0] += time[hi]
                hi += 1
            }
            while lo < hi, days[lo].day < d.day.addingTimeInterval(-window) {
                total -= time[lo]
                perPlace[days[lo].place, default: 0] -= time[lo]
                lo += 1
            }
            guard d.place >= 0, let here = perPlace[d.place], here >= Double(Self.livedDays), here * 2 >= total else { continue }
            let span = d.day.addingTimeInterval(-window)...d.day.addingTimeInterval(window)
            var spans = result.spans[d.place] ?? []
            if let last = spans.last, last.upperBound >= span.lowerBound {
                spans[spans.count - 1] = last.lowerBound...span.upperBound
            } else {
                spans.append(span)
            }
            result.spans[d.place] = spans
        }
        result.movedOn = movedOn(after: Self.livedDays) { coordinate, date in
            centers(at: date, of: result).contains { GeoMath.distance($0, coordinate) <= homeRadius }
        }
        return result
    }

    /// The centres of the habitual area at `date` the user also lived at (`lived`).
    func centers(at date: Date, of lived: Lived) -> [GeoCoordinate] {
        homes(at: date).filter { lived.spans[$0]?.contains { $0.contains(date) } ?? false }.map { centers[$0] }
    }
}
