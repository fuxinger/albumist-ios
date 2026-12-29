#if ALBUMIST_OWNER
import Foundation

/// What the check of the strangers' libraries waits for (A243). It always comes last: Fuchs' own photos and the self-test go first.
enum OwnerStrangersWait: String, Codable, Sendable {
    /// Albumist analyses his own photos.
    case ownPhotos
    /// The big self-test looks, plays or opens something.
    case selfTest
    case lowPowerMode
    case warmth
    /// iOS has little memory left for the app (`OwnerMemory.isShort`): it goes on after a new start.
    case memory
    /// So much is left that it would empty the battery.
    case power
    case battery
    case wifi
    /// Vision answers nothing while the app is behind others. Never asked for before: `init` does not know it.
    case behind

    struct Iphone: Equatable, Sendable {
        var analyses = false
        var isChecked = false
        /// 0 to 1; nil: it does not say, as in the simulator.
        var battery: Double?
        var isOnPower: Bool?
        var savesPower = false
        var isHot = false
        var isShort = false
        var isOnWiFi = true
    }

    /// More photos than this only on power, and fewer only while the battery holds more than `leastBattery`.
    static let mostOnBattery = 500, leastBattery = 0.3

    /// nil: it may go on. `left`: so many photos have no answer yet.
    init?(_ iphone: Iphone, left: Int) {
        if iphone.analyses { self = .ownPhotos }
        else if iphone.isChecked { self = .selfTest }
        else if iphone.savesPower { self = .lowPowerMode }
        else if iphone.isHot { self = .warmth }
        else if iphone.isShort { self = .memory }
        else if iphone.isOnPower == false, left > Self.mostOnBattery { self = .power }
        else if iphone.isOnPower == false, let battery = iphone.battery, battery < Self.leastBattery { self = .battery }
        else if !iphone.isOnWiFi, left > 0 { self = .wifi }
        else { return nil }
    }
}

/// One stretch of the work without a break: how fast it went where, how warm the iPhone got and what it cost.
struct OwnerStrangersStretch: Codable, Equatable, Sendable {
    enum Place: String, Codable, Sendable {
        /// The app was on the screen.
        case front
        /// iOS let it go on behind other apps.
        case behind
        /// The charging window of the night.
        case night
    }

    var place: Place
    var began: Date
    var seconds = 0.0
    var photos = 0
    var bytes = 0
    /// The battery at its begin and end, 0 to 1; nil: the iPhone does not say.
    var battery: [Double]?
    /// The warmest it got, as `ProcessInfo.ThermalState` counts, 0 to 3.
    var warmest = 0
    /// Why it ended: another place, a wait, the end of the work, or `held`. nil: the app ended with it.
    var end: String?

    /// iOS stopped the app for a while.
    static let held = "held"
}

/// Writes down how the work goes: Fuchs asked whether it runs in the background, and only his iPhone can tell. It hears of the time every few
/// seconds and with each photo; a longer silence means that iOS held the app.
struct OwnerStrangersLog: Equatable, Sendable {
    private(set) var stretches: [OwnerStrangersStretch]
    private var isOpen = false
    private var last = Date.distantPast

    static let silence = 30.0

    init(_ before: [OwnerStrangersStretch] = []) { stretches = before }

    /// The work goes on, here and now.
    mutating func goes(on place: OwnerStrangersStretch.Place, _ now: Date, battery: Double? = nil, warmth: Int = 0) {
        if isOpen, now.timeIntervalSince(last) > Self.silence { close(OwnerStrangersStretch.held) }
        if isOpen, let open = stretches.last, open.place != place {
            grow(now, battery, warmth)
            close(place.rawValue)
        }
        if !isOpen {
            stretches.append(.init(place: place, began: now, battery: battery.map { [$0, $0] }))
            isOpen = true
        }
        grow(now, battery, warmth)
    }

    /// It waits or has ended.
    mutating func ends(_ why: String, _ now: Date) {
        guard isOpen else { return }
        if now.timeIntervalSince(last) <= Self.silence { grow(now, nil, 0) }
        close(why)
    }

    mutating func loaded(_ bytes: Int) { if isOpen { stretches[stretches.count - 1].bytes += bytes } }
    mutating func answered() { if isOpen { stretches[stretches.count - 1].photos += 1 } }

    private mutating func grow(_ now: Date, _ battery: Double?, _ warmth: Int) {
        let at = stretches.count - 1
        // Never backwards, should the clock of the iPhone be set.
        stretches[at].seconds = max(stretches[at].seconds, (now.timeIntervalSince(stretches[at].began) * 10).rounded() / 10)
        stretches[at].warmest = max(stretches[at].warmest, warmth)
        if let battery, let begin = stretches[at].battery?.first { stretches[at].battery = [begin, battery] }
        last = now
    }

    private mutating func close(_ why: String) {
        stretches[stretches.count - 1].end = why
        isOpen = false
    }
}
#endif
