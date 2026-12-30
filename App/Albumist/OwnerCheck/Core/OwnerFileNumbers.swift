#if ALBUMIST_OWNER
import Foundation
import AlbumistCore

/// Whose photos these are by the running numbers of their file names (T21, Z274; Fuchs 30.12.2026: „was ist mit diesen fortlaufenden Nummern in den
/// Fotos?“ and „keine Nummer ist auch eine Nummer“). It only counts, for the report: no rule of the trips uses it, and no name, number, place or
/// single photo is in it.
struct OwnerFileNumbers: Sendable {
    enum Kind: String, CaseIterable, Sendable {
        /// The number fits between the shots around it.
        case row = "in the own row"
        /// It does not: another iPhone's or camera's.
        case out = "out of it"
        /// It does not either, but fits the day the photo came to this library, more than a day after it was taken.
        case came = "fits the day it came"
        /// Before the row begins, after it ends, or too few shots around it.
        case untold = "not to be told"
        /// No such number, but the kind or the name of a camera's own photo.
        case camera = "none, a camera's"
        case messenger = "none, a messenger's"
        case other = "none, another name"
        case nameless = "no name"
    }

    struct Tally: Equatable, Sendable {
        var photos = 0
        var placed = 0
        /// Came more than a day after they were taken.
        var late = 0
        /// The trips and the counted countries that have only such photos, and those that have nine of ten.
        var trips = 0
        var tripsNearly = 0
        var countries = 0
        var countriesNearly = 0
    }

    /// What the numbers of a whole trip say, against the row before and after it.
    enum Verdict: String, CaseIterable, Sendable {
        case own, foreign, both, untold

        /// `fits`: of each of its numbers.
        init(_ fits: [Bool]) {
            let share = Double(fits.count { $0 }) / Double(max(fits.count, 1))
            self = fits.count < 5 ? .untold : share >= 0.6 ? .own : share <= 0.1 ? .foreign : .both
        }
    }

    private(set) var tallies: [Kind: Tally] = [:]
    private(set) var verdicts: [Verdict: Int] = [:]
    /// Of the foreign trips: every photo came later than a day; and the countries there are photos of on such trips only.
    private(set) var foreignLate = 0
    private(set) var foreignCountries = 0
    /// Surely this iPhone's or another of his: how many of the screenshots with a number are in the row, of those that can be told.
    private(set) var screenshots = (row: 0, told: 0)
    /// So often a number of anybody would fit too, by the row and by the day it came; and how many were asked for that day.
    private(set) var chance = (row: 0.0, came: 0.0)
    private(set) var asked = 0
    private(set) var rounds = 0.0
    private(set) var seconds = 0.0

    /// `countries`: those the app counts. `added`: when each photo came, as Photos says; one it says nothing of never fits that day.
    init(_ facts: [AssetFacts], trips: [Trip], countries: Set<String>, added: [AssetID: Date]) {
        let begun = ContinuousClock.now
        let shots = facts.compactMap { fact -> Shot? in
            guard let time = fact.asset.creationDate, let number = fact.asset.originalFilename.flatMap(Self.number) else { return nil }
            return Shot(photo: fact.id, time: time, number: number)
        }.sorted { ($0.time, $0.number, $0.photo) < ($1.time, $1.number, $1.photo) }
        let row = OwnerNumberRow(shots.map { ($0.time, $0.number) })
        rounds = row.rounds
        let late = Set(facts.lazy.filter { fact in
            fact.asset.creationDate.flatMap { taken in added[fact.id].map { $0.timeIntervalSince(taken) > OwnerArrivals.day } } ?? false
        }.map(\.id))
        var kinds = numbered(shots, in: row, late: late, added: added)
        for fact in facts {
            let kind = kinds[fact.id] ?? Self.kindWithoutNumber(fact)
            kinds[fact.id] = kind
            tallies[kind, default: .init()].photos += 1
            if fact.asset.location != nil { tallies[kind]?.placed += 1 }
            if late.contains(fact.id) { tallies[kind]?.late += 1 }
            if fact.asset.subtypes.contains(.screenshot), [.row, .out, .came].contains(kind) {
                screenshots.told += 1
                if kind == .row { screenshots.row += 1 }
            }
        }
        for trip in trips { count(trip.allAssetIDs.compactMap { kinds[$0] }, \.trips, \.tripsNearly) }
        let foreign = judge(trips, shots, row, late: late)
        for photos in Dictionary(grouping: facts.filter { !$0.asset.isScreenshotLike && !$0.atHome }, by: { $0.gpsPlace.flatMap(OwnerCountries.code) })
            where photos.key.map(countries.contains) ?? false {
            count(photos.value.compactMap { kinds[$0.id] }, \.countries, \.countriesNearly)
            if photos.value.allSatisfy({ foreign.contains($0.id) }) { foreignCountries += 1 }
        }
        seconds = begun.duration(to: .now) / .seconds(1)
    }

    private struct Shot {
        var photo: AssetID
        var time: Date
        var number: Int
    }

    /// "IMG_4711.HEIC" and, edited on the iPhone, "IMG_E4711.JPG": 4711.
    static func number(in name: String) -> Int? {
        var rest = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()[...]
        guard rest.hasPrefix("img_") else { return nil }
        rest = rest.dropFirst(4)
        if rest.first == "e" { rest = rest.dropFirst() }
        let digits = rest.prefix { $0.isASCII && $0.isNumber }
        guard digits.count == 4, rest.dropFirst(4).first.map({ ". (".contains($0) }) ?? true else { return nil }
        return Int(digits)
    }

    private static func kindWithoutNumber(_ fact: AssetFacts) -> Kind {
        guard fact.asset.originalFilename?.isEmpty == false else { return .nameless }
        // Its number says nothing without a date.
        if fact.asset.originalFilename.flatMap(number) != nil { return .untold }
        if fact.isForwarded || ForwardedMedia.isForwarded(fact.asset, inMessengerAlbum: false) { return .messenger }
        // Whether it would stay one's own in a messenger's album: a Live Photo, a HEIC, a camera's name.
        return ForwardedMedia.isForwarded(fact.asset, inMessengerAlbum: true) ? .other : .camera
    }

    private mutating func numbered(_ shots: [Shot], in row: OwnerNumberRow, late: Set<AssetID>, added: [AssetID: Date]) -> [AssetID: Kind] {
        var kinds: [AssetID: Kind] = [:], told = 0
        for (index, shot) in shots.enumerated() {
            var kind = Kind.untold
            if let gap = row.gap(from: index, to: index) {
                kind = gap.holds(shot.number) ? .row : .out
                chance.row += gap.chance
                told += 1
            }
            if kind != .row, late.contains(shot.photo), let gap = added[shot.photo].flatMap(row.gap(at:)) {
                asked += 1
                chance.came += gap.chance
                if gap.holds(shot.number) { kind = .came }
            }
            kinds[shot.photo] = kind
        }
        chance = (chance.row / Double(max(told, 1)), chance.came / Double(max(asked, 1)))
        return kinds
    }

    /// Counts a trip or a country with these photos where one kind has them all, or nine of ten.
    private mutating func count(_ kinds: [Kind], _ all: WritableKeyPath<Tally, Int>, _ nearly: WritableKeyPath<Tally, Int>) {
        for (kind, photos) in Dictionary(kinds.map { ($0, 1) }, uniquingKeysWith: +) where photos * 10 >= kinds.count * 9 {
            tallies[kind]?[keyPath: nearly] += 1
            if photos == kinds.count { tallies[kind]?[keyPath: all] += 1 }
        }
    }

    /// The photos of the trips whose numbers are a stranger's.
    private mutating func judge(_ trips: [Trip], _ shots: [Shot], _ row: OwnerNumberRow, late: Set<AssetID>) -> Set<AssetID> {
        let places = Dictionary(shots.enumerated().map { ($1.photo, $0) }, uniquingKeysWith: { first, _ in first })
        var foreign: Set<AssetID> = []
        for trip in trips {
            let photos = trip.allAssetIDs, own = photos.compactMap { places[$0] }
            guard let first = own.min(), let last = own.max(), let gap = row.gap(from: first, to: last) else {
                verdicts[.untold, default: 0] += 1
                continue
            }
            let verdict = Verdict(own.map { gap.holds(shots[$0].number) })
            verdicts[verdict, default: 0] += 1
            guard verdict == .foreign else { continue }
            foreign.formUnion(photos)
            if late.isSuperset(of: photos) { foreignLate += 1 }
        }
        return foreign
    }

    /// Some lines more for the diagnostic report in the file.
    var lines: [String] {
        func percent(_ share: Double) -> String { "\(DiagnosticNumbers.whole(share * 100)) %" }
        let numbered = [Kind.row, .out, .came, .untold].reduce(0) { $0 + (tallies[$1]?.photos ?? 0) }
        let trips = Verdict.allCases.map { "\($0.rawValue) \(verdicts[$0] ?? 0)" }.joined(separator: ", ")
        return ["running numbers: \(numbered) photos have one, the counter went round \(String((rounds * 10).rounded() / 10)) times, "
                    + "any number would fit the row in \(percent(chance.row)); screenshots in the row \(screenshots.row) of \(screenshots.told); "
                    + "asked for the day it came \(asked), any would fit in \(percent(chance.came)); in \(Int((seconds * 1_000).rounded())) ms",
                "running numbers of whole trips: \(trips); foreign with every photo a day later \(foreignLate), "
                    + "countries on foreign trips only \(foreignCountries)"]
            + Kind.allCases.compactMap { kind in
                tallies[kind].map {
                    "running number \(kind.rawValue): photos \($0.photos), with a place \($0.placed), a day later \($0.late); trips of these only \($0.trips), "
                        + "nine of ten \($0.tripsNearly); countries \($0.countries), nine of ten \($0.countriesNearly)"
                }
            }
    }
}
#endif
