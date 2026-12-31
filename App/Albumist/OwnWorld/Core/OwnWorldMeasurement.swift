#if ALBUMIST_OWNER
import Foundation
import AlbumistCore

/// How the own world did under the last film that had it, for the diagnosis report: numbers and fixed words only, no place.
struct OwnWorldMeasurement: Codable, Hashable, Sendable {
    /// Why Apple's map showed instead, or came back.
    enum Problem: String, Codable, Sendable {
        case reduceMotion = "Reduce Motion"
        case noPackage = "no landscape on the iPhone"
        case page = "the page stopped with an error"
        case wrongPicture = "the page's own check failed"
        case heights = "no heights"
        case way = "the flight was refused"
        case late = "not ready in time"
        case ended = "iOS ended the page"
        case silent = "the page drew no more"
        case network = "the network could not be shut off"
        case room = "not enough free addresses in one piece"
    }

    struct Memory: Codable, Hashable, Sendable {
        var before: Int?
        /// The most while both maps were there, and while only ours was shown.
        var both: Int?
        var most: Int?
        var after: Int?
    }

    /// The app's room for addresses: before the page was made, as the film closed, and three seconds later. `opened`: which page of this
    /// launch it was, because WebKit may keep for good what it takes for the first one.
    struct Addresses: Codable, Hashable, Sendable {
        var opened: Int
        var before: AddressSpace?
        var film: AddressSpace?
        var after: AddressSpace?

        /// Megabytes in one piece below which the app would not live through a page. The first page of a launch lets WebKit take about 1,800 MB
        /// for good (Mac run 52369436314; other developers measured 1 to 2 GB on iPhones), later ones take nothing more. Far below what a
        /// fresh app has, about 6,000 MB on iOS 27: rather a page too many than none for no reason.
        static let least = (first: 1_024, later: 256)

        /// Where the system does not say, the page is tried.
        var hasRoom: Bool { (before?.largest ?? .max) >= (opened > 1 ? Self.least.later : Self.least.first) }
    }

    /// The photos the film was to end in softly (`OwnWorldPhotos`), how many of them the page took, at how many it does not show their place,
    /// and how many points at most its place and the app's lay apart.
    struct Photos: Codable, Hashable, Sendable {
        var asked: Int
        var taken: Int
        var hidden: Int
        var apart: Double?
    }

    var look: OwnWorldLook
    var number: Int?
    /// Milliseconds from the film's making to the page's first right picture, and to the finished flight.
    var ready: Int?
    var flight: Int?
    /// The pictures a second the page means to draw: 60, or 30 where the iPhone cannot do more.
    var rate: Int?
    /// The film's time from which it showed, and until when, where Apple's map came back.
    var from: Double?
    var until: Double?
    var problem: Problem?
    /// What the page said as it failed.
    var word: String?
    var ends = 0
    var beats: [OwnWorldMessage.Beat] = []
    /// Milliseconds the page's picture was off the film's clock.
    var offsets: [Double] = []
    var corrections = 0
    var farthest = 0.0
    /// Pictures of the film whose camera the page could not know: a fan guessed wrong.
    var strays = 0
    var memory = Memory()
    /// Nil in a measurement kept by a build before it.
    var addresses: Addresses?
    var heat: [Int] = []
    var lowPower = false
    /// The closing album got the page's picture, not Apple's.
    var hasLastPicture: Bool?
    /// The closing album's double page shows the landscape from above, not Apple's picture (`OwnWorldAbove`).
    var hasOwnPage: Bool?
    /// The page drew the film's line itself (`OwnWorldThread`), not the film.
    var drawsLine: Bool?
    /// Nil where the landscape takes none.
    var photos: Photos?
    /// Nil where no photo was found exactly.
    var exact: OwnWorldExactMeasurement?
    /// How the film may end in its photos (`OwnWorldLandings`); nil where the landscape brings no network for it.
    var landings: LandingResults?
    /// Milliseconds until the page had given it, also where the album did not wait so long.
    var picture: Int?
    /// Where they went: until the page's next frame, for making the picture, on its way into the app, for unpacking it.
    var pictureSteps: [Int]?

    /// A film of ten minutes at most; the page beats once a second.
    static let mostBeats = 600

    mutating func take(_ beat: OwnWorldMessage.Beat, off: Double?) {
        guard beats.count < Self.mostBeats else { return }
        beats.append(beat)
        if let off { offsets.append(off * 1_000) }
    }

    var lines: [String] {
        func say(_ value: Int?) -> String { value.map(String.init) ?? "?" }
        func say(_ value: Double?, _ places: Int = 1) -> String { value.map { String(format: "%.\(places)f", $0) } ?? "?" }
        var lines = ["own world: look \(look.rawValue), edition \(say(number)), page ready after \(say(ready)) ms, flight after \(say(flight)) ms, "
                     + "shown from \(say(from)) s" + (until.map { " until \(say($0)) s" } ?? "")
                     + (rate.map { ", made for \($0) pictures a second" } ?? "")
                     + (drawsLine.map { ", line drawn by \($0 ? "the page" : "the film")" } ?? "")]
        if let problem { lines.append("own world: Apple's map instead, \(problem.rawValue)" + (word.map { ": \(Self.plain($0))" } ?? "")) }
        if !beats.isEmpty {
            let steps = beats.map(\.step), graphics = beats.compactMap(\.graphics).max()
            lines.append("own world: \(beats.count) beats, "
                         + "pictures a second \(say(Self.middle(beats.map(\.pictures)))) (least \(say(beats.map(\.pictures).min()))), "
                         + "ms between them \(say(Self.middle(beats.map(\.milliseconds)))), slowest twentieth \(say(Self.middle(beats.map(\.slowest)))) "
                         + "(most \(say(beats.map(\.slowest).max()))), sharpness step \(steps.min() ?? 0) to \(steps.max() ?? 0), "
                         + "scale \(say(beats.map(\.scale).min(), 2))"
                         + (graphics.map { ", graphics about \(Int(min(max($0, 0), OwnWorldMessage.most))) MB" } ?? ""))
        }
        let hitches = beats.compactMap(\.hitches)
        if !hitches.isEmpty {
            let worst = beats.compactMap(\.worst).max { $0.milliseconds < $1.milliseconds }
            lines.append("own world: \(hitches.reduce(0, +)) hitches" + (worst.map {
                ", the longest \(say($0.milliseconds, 0)) ms at \(say($0.time)) s" + ($0.cause.isEmpty ? "" : ": \(Self.plain($0.cause))")
            } ?? ""))
        }
        if let photos {
            lines.append("own world: \(photos.asked) stops end softly in their photo, \(photos.taken) taken by the page, place hidden at \(photos.hidden)"
                         + (photos.apart.map { ", page and app at most \(say($0)) points apart" } ?? ""))
        }
        if let exact { lines.append(exact.line) }
        lines += landings?.lines ?? []
        lines.append("own world: clock set right \(corrections) times, at most \(say(farthest * 1_000, 0)) ms"
                     + (offsets.isEmpty ? "" : ", off by \(say(Self.middle(offsets.map(abs)))) ms (most \(say(offsets.map(abs).max())))")
                     + ", strayed pictures \(strays)" + (hasLastPicture.map { ", last picture \($0 ? "ours" : "Apple's")" } ?? "")
                     + (picture.map { ", the page gave it after \($0) ms" } ?? "")
                     + (pictureSteps.flatMap { $0.count == 4 ? " (waited \($0[0]), made \($0[1]), sent \($0[2]), read \($0[3]))" : nil } ?? "")
                     + (hasOwnPage.map { ", the album's page \($0 ? "ours" : "Apple's")" } ?? ""))
        lines.append("own world: app memory \(say(memory.before)) MB before, \(say(memory.both)) with both maps, \(say(memory.most)) most, "
                     + "\(say(memory.after)) after; page ended \(ends) times; heat \(say(heat.min())) to \(say(heat.max())), low power \(lowPower ? 1 : 0)")
        if let addresses, let before = addresses.before {
            lines.append("own world: page \(addresses.opened) of this launch, addresses before: \(before.line)")
            if let film = addresses.film { lines.append("own world: addresses at the film's end: \(film.change(since: before))") }
            if let after = addresses.after { lines.append("own world: addresses after: \(after.change(since: before)); now \(after.line)") }
        }
        return lines
    }

    private static func middle(_ values: [Double]) -> Double? {
        let sorted = values.sorted()
        return sorted.isEmpty ? nil : sorted[sorted.count / 2]
    }

    /// The page's own words come into the report as plain letters on one line.
    private static func plain(_ word: String) -> String {
        String(word.unicodeScalars.filter { $0.isASCII && $0.value >= 32 }.map(Character.init))
    }
}
#endif
