#if ALBUMIST_OWNER
import Foundation

/// One of many things the big self-test looks at one after the other on the screen: a trip's film, a page.
protocol OwnerKeptItem: Codable, Equatable, Sendable {
    /// Which one: of one that was looked at again only the last time counts.
    var kept: String { get }
    var build: String { get }
    var isFaulty: Bool { get }
    /// How long it took; nil: it was not whole, so it says nothing about the others.
    var took: Double? { get }
}

/// What was looked at so far, kept on the iPhone from one time to the next: it goes on with what is left. A new build looks at all of it
/// again.
struct OwnerKept<Item: OwnerKeptItem>: Codable, Equatable, Sendable {
    var build: String
    private(set) var items: [Item] = []

    init(build: String) { self.build = build }

    /// What was kept, if it is this build's.
    init(_ data: Data?, build: String) {
        let kept = data.flatMap { try? JSONDecoder().decode(OwnerKept<Item>.self, from: $0) }
        self = kept?.build == build ? kept ?? .init(build: build) : .init(build: build)
    }

    mutating func keep(_ item: Item) {
        items.removeAll { $0.kept == item.kept }
        items.append(item)
    }

    func left(of all: [String]) -> [String] {
        let done = Set(items.map(\.kept))
        return all.filter { !done.contains($0) }
    }

    /// How many of `all` were looked at and how many of them have a fault.
    func counts(of all: [String]) -> (done: Int, faulty: Int) {
        let there = Set(all), ours = items.filter { there.contains($0.kept) }
        return (ours.count, ours.count(where: \.isFaulty))
    }

    /// How long `count` more take, as long as those before did, seconds; `usual`: one before any was measured, `between`: after each.
    func seconds(for count: Int, usual: Double, between: Double) -> Double {
        let took = items.compactMap(\.took)
        return Double(count) * (took.isEmpty ? usual : took.reduce(0, +) / Double(took.count) + between)
    }
}

extension OwnerFilm: OwnerKeptItem {
    var kept: String { trip }
    var isFaulty: Bool { faults.contains { $0.rule.isFault } }
    var took: Double? { end == .whole ? seconds : nil }
}

extension OwnerScreen: OwnerKeptItem {
    var kept: String { stop.id }
    var isFaulty: Bool { faults.contains { $0.rule.isFault } }
    var took: Double? { seconds }
}

/// What the next one waits for: a measurement on a warm iPhone, or on one that saves power, says nothing about the app.
enum OwnerWait: Equatable, Sendable {
    /// The app is not on the screen.
    case away
    case power
    case lowPowerMode
    case warmth
    /// iOS has little memory left for the app (`OwnerMemory.isShort`): only a new start gives it back.
    case memory

    struct Iphone: Equatable, Sendable {
        var isActive = true
        /// nil: it does not say, as in the simulator.
        var isOnPower: Bool?
        var savesPower = false
        var isHot = false
        var isShort = false
    }

    init?(_ iphone: Iphone) {
        if !iphone.isActive { self = .away }
        else if iphone.isOnPower == false { self = .power }
        else if iphone.savesPower { self = .lowPowerMode }
        else if iphone.isHot { self = .warmth }
        else if iphone.isShort { self = .memory }
        else { return nil }
    }
}
#endif
