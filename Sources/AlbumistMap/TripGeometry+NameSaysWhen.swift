import Foundation
import AlbumistCore

extension TripGeometry {
    /// The trip's name already says when it was (`NameSaysWhen`): one of its months, as its days have them, by name
    /// with its year. Then the map's list and the start page say its time only once (Fuchs' iPhone, 4.12.2026).
    public func nameSaysWhen(_ name: String) -> Bool {
        let first = LocalDay(dayNumber: firstDay.dayNumber), last = LocalDay(dayNumber: lastDay.dayNumber)
        let months = NameSaysWhen.months(from: (first.year, first.month), to: (last.year, last.month))
        return NameSaysWhen.check(name, months: months)
    }
}
