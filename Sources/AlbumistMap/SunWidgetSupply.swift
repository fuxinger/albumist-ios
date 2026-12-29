import AlbumistCore
import AlbumistSunWidget
import Foundation

/// Which scenes the sun widget lacks for the days to come, and what each is made from (A254, E30-203). How one is made says the caller: only the
/// app has the photos.
public struct SunWidgetSupply: Sendable {
    /// What a scene is made from.
    public enum Source: Hashable, Sendable {
        case photo(SunWidgetChoice.Candidate)
        /// One of Albumist's own landscapes, by its name.
        case landscape(String)

        /// `SunWidgetPlan.Scene.source`.
        public var name: String {
            switch self {
            case .photo(let candidate): candidate.photo.rawValue
            case .landscape(let name): name
            }
        }
    }

    public enum Outcome: Sendable {
        case made(SunWidgetPlan.Scene)
        /// The sun has no room in it; in this size it is never tried again.
        case noRoom
        /// Not sharp on the iPhone (only in iCloud), not in sight any more: perhaps another day.
        case notHere
        /// No further scene is begun.
        case stopped
    }

    let choice: SunWidgetChoice
    let landscapes: [String]
    /// The day of the first scene, counted as `LocalTime.day` does.
    let today: Int
    public private(set) var notes: SunWidgetNotes
    /// The days of each size, nil where a scene is lacking.
    public private(set) var days: [SunWidgetSize: [SunWidgetPlan.Scene?]]

    public init(choice: SunWidgetChoice, landscapes: [String], today: Int, notes: SunWidgetNotes, days: [SunWidgetSize: [SunWidgetPlan.Scene?]]) {
        (self.choice, self.landscapes, self.today, self.notes, self.days) = (choice, landscapes, today, notes, days)
        (self.notes.photos, self.notes.trips) = (choice.count, choice.tripCount)
    }

    /// Goes on from the plan there is.
    /// - Parameters:
    ///   - date: today, on the iPhone's clock.
    ///   - ahead: for how many days the sizes in use are prepared; of the others one scene is kept ready, so that a widget just added shows
    ///     something at once.
    ///   - trip: what the trip of a photo's scene is called now; nil: that photo may not show any more.
    public init(from plan: SunWidgetPlan?, at date: Date, today: Int, inUse: Set<SunWidgetSize>, ahead: Int, choice: SunWidgetChoice, landscapes: [String],
                notes: SunWidgetNotes, calendar: Calendar, trip: (SunWidgetPlan.Scene) -> SunWidgetPlan.Trip?) {
        // A landscape stands in for photos only while there are none.
        let lacksPhotos = choice.count == 0
        func current(_ scene: SunWidgetPlan.Scene?, _ size: SunWidgetSize) -> SunWidgetPlan.Scene? {
            guard var scene else { return nil }
            guard let old = scene.trip else { return landscapes.contains(scene.source) && (!size.showsPhotos || lacksPhotos) ? scene : nil }
            guard size.showsPhotos, let now = trip(scene) else { return nil }
            scene.trip = SunWidgetPlan.Trip(id: now.id, firstDay: now.firstDay, title: now.title, month: old.month)
            return scene
        }
        var days: [SunWidgetSize: [SunWidgetPlan.Scene?]] = [:]
        for size in SunWidgetSize.allCases {
            if inUse.contains(size) {
                let there = plan?.ahead(size, from: date, days: ahead, calendar: calendar) { current($0, size) != nil }
                days[size] = there?.map { current($0, size) } ?? Array(repeating: nil, count: ahead)
            } else {
                days[size] = [plan?.scenes[size.rawValue]?.compactMap { current($0, size) }.first]
            }
        }
        self.init(choice: choice, landscapes: landscapes, today: today, notes: notes, days: days)
    }

    /// Makes what is lacking, today in every size first, the large one before the others.
    /// - Parameters:
    ///   - make: makes the scene of the day the number stands for (0: today).
    ///   - isUsable: after today's scenes, and at the end: what there is may be shown.
    /// - Returns: false where it was stopped.
    public mutating func fill(make: (Source, SunWidgetSize, Int) async -> Outcome, isUsable: (Self) async -> Void) async -> Bool {
        for day in 0..<(days.values.map(\.count).max() ?? 0) {
            var madeOne = false
            for size in [SunWidgetSize.large, .medium, .small] where days[size].map({ $0.indices.contains(day) && $0[day] == nil }) ?? false {
                switch await scene(size, day, make) {
                case .made(let scene):
                    days[size]?[day] = scene
                    madeOne = true
                case .stopped: return false
                case .noRoom, .notHere: break
                }
            }
            if day == 0, madeOne { await isUsable(self) }
        }
        await isUsable(self)
        return true
    }

    /// The first photo of the day's order the sun has room in; without one a landscape of the app.
    private mutating func scene(_ size: SunWidgetSize, _ day: Int, _ make: (Source, SunWidgetSize, Int) async -> Outcome) async -> Outcome {
        let photos = size.showsPhotos ? choice.order(for: today + day).map(Source.photo) : []
        let first = landscapes.isEmpty ? 0 : (((today + day) % landscapes.count) + landscapes.count) % landscapes.count
        for source in photos + (landscapes[first...] + landscapes[..<first]).map(Source.landscape) where !notes.hasNoRoom(source.name, size) {
            switch await make(source, size, day) {
            case .made(let scene):
                notes.made += 1
                return .made(scene)
            case .noRoom: notes.noRoom(source.name, size)
            case .notHere: notes.notHere += 1
            case .stopped: return .stopped
            }
        }
        return .notHere
    }

    /// The scenes for the plan: every day has one as soon as there is one.
    public var scenes: [SunWidgetSize: [SunWidgetPlan.Scene]] { days.mapValues(SunWidgetPlan.filled).filter { !$0.value.isEmpty } }
}
