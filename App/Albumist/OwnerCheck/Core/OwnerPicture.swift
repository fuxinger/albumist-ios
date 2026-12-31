#if ALBUMIST_OWNER
import Foundation
import AlbumistCore

/// One photo Albumist shows by itself, as a cover or in a film, looked at once more on Fuchs' iPhone (E30-164): the analysis chose it from
/// what it read of a small preview, here it is read large. What is read is forgotten at once: only counts and shares are kept, and in the
/// report the photo is its number.
struct OwnerPicture: Codable, Equatable, Sendable {
    /// Where Albumist shows it.
    enum Place: String, Codable, CaseIterable, Sendable { case cover, film }

    struct Shown: Hashable, Sendable {
        var photo: AssetID
        var suggestion: AlbumistID
        var place: Place
    }

    /// Stays on the iPhone.
    var photo: String
    var build: String
    /// nil: it could not be read, as one that is only in iCloud.
    var look: Look?
    var seconds: Double
    /// Read while the app was in the background: iOS 27 keeps the Neural Engine from it there (Z670), and it may take longer.
    var isBehind = false

    struct Look: Codable, Equatable, Sendable {
        /// Its longer side, pixels.
        var pixels: Int
        /// Lines of text, and how much of the picture they cover, hundredths.
        var lines = 0
        var textShare = 0
        /// The text looks like a card, a statement, an ID or a medical paper (`TextMinimizer.looksSensitive`).
        var isSecret = false
        /// Bar codes and QR codes.
        var codes = 0
        /// How much of the picture the outline of a paper covers, hundredths; nil: no paper.
        var paper: Int?
        /// Vision's rating, −1 to 1, and whether it takes the picture for a paper or a note.
        var beauty: Double?
        var isUtility = false
        /// Faces large enough to see their eyes, and those with both eyes closed.
        var faces = 0
        var eyesClosed = 0

        /// It shows a paper, not a street with a few signs.
        var isPaper: Bool {
            let isWritten = lines >= OwnerPicture.leastLines
            return isWritten && (isUtility || (paper ?? 0) >= OwnerPicture.leastPaper || textShare >= OwnerPicture.leastText)
        }
    }

    /// From so many lines, and so much of the picture under a paper or under text, it is a paper: hundredths.
    static let leastLines = 5, leastPaper = 30, leastText = 15

    enum Rule: String, CaseIterable, Sendable {
        case secret = "C1 a secret paper"
        case kind = "C2 a screenshot or a paper"
        case unfit = "C3 a photo not fit to show"
        case secretWord = "C4 a word of a secret paper"
        case paper = "C5 it looks like a paper"
        case eyes = "C6 closed eyes"
        case dull = "C7 blurred or empty"
        case unread = "C8 it could not be read"

        /// The others are only worth a look: a sign in a street has words too, and nobody can tell a blink from a smile for sure.
        var isFault: Bool {
            switch self {
            case .secret, .kind: true
            case .unfit, .secretWord, .paper, .eyes, .dull, .unread: false
            }
        }
    }

    /// What is wrong with showing it; `rank`: what the app knows of it (`PreviewRank`).
    func faults(_ rank: PreviewRank) -> [Rule] {
        var faults: [Rule] = []
        // No cover and no film may show these at all, whatever this look says.
        if rank == .sensitive || rank == .document { faults.append(.kind) }
        if rank == .unfit { faults.append(.unfit) }
        guard let look else { return faults + [.unread] }
        if look.isSecret { faults.append(look.isPaper ? .secret : .secretWord) }
        else if look.isPaper { faults.append(.paper) }
        if look.eyesClosed > 0 { faults.append(.eyes) }
        if rank != .unfit, let beauty = look.beauty, beauty < PreviewRank.unfitBelow { faults.append(.dull) }
        return faults
    }
}

extension OwnerPicture: OwnerKeptItem {
    var kept: String { photo }
    var isFaulty: Bool { look?.isSecret == true && look?.isPaper == true }
    var took: Double? { look == nil ? nil : seconds }
}

/// The photos to look at in a pass, and what reads them.
struct OwnerPictures: Sendable {
    var shown: [OwnerPicture.Shown]
    /// Those looked at before, by this build.
    var kept: OwnerKept<OwnerPicture>
    /// How long this pass may read; the next one goes on with what is left.
    var seconds: Double
    var look: @Sendable (AssetID) async throws -> OwnerPicture.Look?
    var isBehind: @Sendable () async -> Bool = { false }
    /// Keeps what was read so far.
    var keep: @Sendable (OwnerKept<OwnerPicture>) async -> Void

    /// So many are read before they are kept.
    static let batch = 20

    /// Reads the photos that are left, the covers first: they are on every screen.
    func looked(stoppingWhen stop: @Sendable () -> Bool, progress: (Double) -> Void = { _ in }) async -> OwnerKept<OwnerPicture> {
        var kept = kept, done = 0
        let order = shown.filter { $0.place == .cover } + shown.filter { $0.place == .film }
        var known = Set<String>()
        let left = kept.left(of: order.map(\.photo.rawValue).filter { known.insert($0).inserted })
        let begun = ContinuousClock.now
        for photo in left {
            let started = ContinuousClock.now
            guard !stop(), begun.duration(to: started) < .seconds(seconds) else { break }
            do {
                let look = try await look(AssetID(photo)), seconds = (started.duration(to: .now) / .milliseconds(1)).rounded() / 1_000
                kept.keep(.init(photo: photo, build: kept.build, look: look, seconds: seconds, isBehind: await isBehind()))
            } catch {
                // Stopped meanwhile: that says nothing about the photo.
                break
            }
            done += 1
            if done % Self.batch == 0 { await keep(kept) }
            let time = (begun.duration(to: .now) / .seconds(1)) / seconds
            progress(max(Double(done) / Double(left.count), min(time, 1)))
        }
        if done % Self.batch != 0 { await keep(kept) }
        return kept
    }

    /// What reading them found.
    struct Looked {
        var checks: [OwnerReport.CheckResult] = [], found: [OwnerReport.Picture] = []
    }

    private struct Broken {
        var suggestion: Int?, photo: Int?, place: OwnerPicture.Place
    }

    /// One line for each rule over the photos looked at, and those with something wrong; none if none is shown. `isOver`: the pass had no more time
    /// for the others.
    static func checks(_ shown: [OwnerPicture.Shown], _ kept: OwnerKept<OwnerPicture>, facts: [AssetFacts],
                       numbers: OwnerNumbers, isOver: Bool = false) -> Looked {
        guard !shown.isEmpty else { return .init() }
        let ranks = PreviewRank.ranks(of: facts), pictures = Dictionary(kept.items.map { ($0.photo, $0) }, uniquingKeysWith: { $1 })
        let photos = Set(shown.map(\.photo)), looked = photos.count { pictures[$0.rawValue] != nil }
        var found: [OwnerReport.Picture] = [], faults: [OwnerPicture.Rule: [Broken]] = [:]
        for one in Set(shown).sorted(by: { ($0.place.rawValue, $0.suggestion.rawValue, $0.photo) < ($1.place.rawValue, $1.suggestion.rawValue, $1.photo) }) {
            guard let picture = pictures[one.photo.rawValue] else { continue }
            let wrong = picture.faults(ranks[one.photo] ?? .photo)
            guard !wrong.isEmpty else { continue }
            let photo = numbers.number(of: one.photo), suggestion = numbers.number(of: one.suggestion)
            for rule in wrong { faults[rule, default: []].append(.init(suggestion: suggestion, photo: photo, place: one.place)) }
            found.append(.init(photo: photo, suggestion: suggestion, place: one.place, rules: wrong.map(\.rawValue), look: picture.look))
        }
        let checks = OwnerPicture.Rule.allCases.map { rule in
            let broken = faults[rule] ?? []
            let how = broken.prefix(OwnerFilm.storiesKept).map { one in
                "\(one.place.rawValue) of suggestion \(one.suggestion.map(String.init) ?? "-"): photo \(one.photo.map(String.init) ?? "-")"
            }
            let numbers = Array(Set(broken.compactMap(\.suggestion))).sorted().prefix(OwnerReport.subjectsKept)
            return OwnerReport.CheckResult(code: rule.rawValue, isFault: rule.isFault, count: looked == 0 ? nil : broken.count,
                                           why: looked == 0 ? SelfCheckKind.Skip.stopped.rawValue : nil, suggestions: Array(numbers), seconds: nil,
                                           how: how.isEmpty ? nil : Array(how),
                                           tried: "\(looked) of \(photos.count) photos" + (rule == .unread ? pace(kept.items) : "")
                                               + (isOver && looked < photos.count ? ", time over" : ""))
        }
        return .init(checks: checks, found: found)
    }

    /// How long reading one took, in front and in the background.
    static func pace(_ pictures: [OwnerPicture]) -> String {
        [false, true].map { isBehind in
            let took = pictures.filter { $0.isBehind == isBehind }.compactMap(\.took)
            guard !took.isEmpty else { return "" }
            let mean = Int((took.reduce(0, +) / Double(took.count) * 1_000).rounded())
            return ", \(isBehind ? "in the background" : "in front") \(took.count) at \(mean) ms each"
        }.joined()
    }
}

extension OwnerReport {
    /// A photo that is shown though something may be wrong with it: its number, never the photo, and no word of what stands on it.
    struct Picture: Codable, Equatable {
        /// Its number in the report's list; nil: it is not in the library any more.
        var photo: Int?
        var suggestion: Int?
        var place: OwnerPicture.Place
        var rules: [String]
        var look: OwnerPicture.Look?
    }
}
#endif
