import Foundation

/// From the regular times at a place to the days in which stays there are no trips.
extension RegularPlaces {
    /// Each proven time holds by itself, with the stays beside it as long as the user was away for no longer than usual in between: whoever
    /// lives there goes away for a weekend, too. Of a time that is not proven only the short stays count, and only at the spot of a proven one:
    /// the nights are missing there because hardly a photo was taken. A stay of more than `longStayDays` never belongs to one.
    static func everydayDays(_ stays: [Stay], _ times: [RegularTime], in photos: [Photo], until lastDay: Int) -> [ClosedRange<Int>] {
        let proven = times.filter(\.isProven)
        guard !proven.isEmpty else { return [] }
        let failed = Set(times.filter { !$0.isProven }.flatMap(\.stays)).subtracting(proven.flatMap(\.stays))
        func mayJoin(_ index: Int) -> Bool { stays.indices.contains(index) && !failed.contains(index) && stays[index].days <= longStayDays }

        var whole: [ClosedRange<Int>] = []
        for time in proven.map(\.stays).sorted(by: { ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound) }) {
            var (first, last) = (time.lowerBound, time.upperBound)
            while mayJoin(first - 1), Double(stays[first].first - stays[first - 1].last) <= often.between { first -= 1 }
            while mayJoin(last + 1), Double(stays[last + 1].first - stays[last].last) <= often.between { last += 1 }
            if let before = whole.last, first <= before.upperBound {
                whole[whole.count - 1] = before.lowerBound...max(before.upperBound, last)
            } else {
                whole.append(first...last)
            }
        }
        var days = whole.map { time in
            let isOpen = time.upperBound == stays.count - 1 && lastDay - stays[time.upperBound].last <= openDays
            return stays[time.lowerBound].first...(isOpen ? Int.max : stays[time.upperBound].last)
        }
        func addShort(_ some: ArraySlice<Stay>) { days += some.filter { $0.days <= shortStayNights }.map { $0.first...$0.last } }
        for (before, after) in zip(whole, whole.dropFirst()) where stays[after.lowerBound].first - stays[before.upperBound].last < betweenDays {
            addShort(stays[(before.upperBound + 1)..<after.lowerBound])
        }
        let homes = proven.compactMap(\.spot)
        for time in times where !time.isProven {
            let own = stays[time.stays], cells = homes.isEmpty ? [:] : staysPerCell(own, in: photos)
            if homes.contains(where: { isFixed(staysAt($0, cells), of: own.count) }) { addShort(own) }
        }
        return Set(days).sorted { ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound) }
    }

    /// Enough stays at one spot, `count`, of `all`: a third, at least four.
    static func isFixed(_ count: Int, of all: Int) -> Bool { count >= 4 && count * 3 >= all }
}
