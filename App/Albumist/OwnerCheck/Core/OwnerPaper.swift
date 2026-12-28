#if ALBUMIST_OWNER
import Foundation
import AlbumistCore

/// Papers made up for the check, drawn on the iPhone and read there as the analysis reads a photo (Z692: Apple's text reading is said to be
/// worse on iOS 27, and an ID it misses could become a cover): how many of their words come back, and whether each is still taken for what
/// it is. Nothing of the user's photos has a part in it.
struct OwnerPaper: Hashable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case card = "ID card", zone = "back of an ID card", note = "note with a password", receipt

        /// The specimen of the German ID card, whose person does not exist, and words of our own.
        var lines: [String] {
            switch self {
            case .card: ["BUNDESREPUBLIK DEUTSCHLAND", "PERSONALAUSWEIS", "MUSTERMANN", "ERIKA", "12.08.1983", "DEUTSCH", "BERLIN", "31.10.2031"]
            case .zone: ["IDD<<T220001293<<<<<<<<<<<<<<<", "8308126<3110315D<<<<<<<<<<<<<4", "MUSTERMANN<<ERIKA<<<<<<<<<<<<<"]
            case .note: ["Willkommen im Ferienhaus", "WLAN: Seeblick", "Passwort: sonne-am-see", "Frühstück ab acht Uhr"]
            case .receipt: ["Café Beispiel", "Kassenbon", "2 Cappuccino 7,80", "1 Apfelkuchen 4,50", "Summe EUR 12,30", "inkl. MwSt. 19 %",
                            "Vielen Dank für Ihren Einkauf"]
            }
        }

        /// Whether the app takes `text` for this paper: nothing of a secret one is stored (`TextMinimizer`), and a receipt is one.
        func isKnown(by text: String) -> Bool {
            switch self {
            case .card, .zone, .note: TextMinimizer.withholdsText(text)
            case .receipt: !TextMinimizer.withholdsText(text) && DocumentAnalyzer().analyze(text: text)?.type == .receipt
            }
        }
    }

    /// How it lies before the camera.
    enum Pose: String, CaseIterable, Sendable {
        case flat, slanted, small
        /// Flat, but narrower than it is: said to bring back what iOS 27 loses (Z692).
        case squeezed

        private var look: (letters: Double, degrees: Double) {
            switch self {
            case .flat, .squeezed: (60, 0)
            case .slanted: (44, 12)
            case .small: (22, 4)
            }
        }

        /// The size of its letters, pixels, and how far it is turned.
        var letters: Double { look.letters }
        var degrees: Double { look.degrees }
        /// How wide it is drawn.
        var squeeze: Double { self == .squeezed ? 0.8 : 1 }
        /// So a paper usually lies there: the app has to know it.
        var isUsual: Bool { self == .flat || self == .slanted }
    }

    var kind: Kind
    var pose: Pose

    static let all = Kind.allCases.flatMap { kind in Pose.allCases.map { OwnerPaper(kind: kind, pose: $0) } }
    /// The picture it is drawn in, pixels.
    static let picture = (width: 2_000.0, height: 1_500.0)
    /// The paper's own size, and from one line to the next.
    var width: Double { pose.letters * 22 }
    var height: Double { lineHeight * Double(kind.lines.count + 2) }
    var lineHeight: Double { pose.letters * 1.6 }

    var words: Set<String> { Self.words(kind.lines.joined(separator: " ")) }

    static func words(_ text: String) -> Set<String> {
        Set(text.precomposedStringWithCanonicalMapping.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 3 })
    }

    /// One paper read: only how much of it, never the text.
    struct Reading: Equatable, Sendable {
        var paper: OwnerPaper
        var found: Int
        var isKnown: Bool
        var seconds: Double

        init(_ paper: OwnerPaper, text: String, seconds: Double) {
            self.paper = paper
            found = paper.words.intersection(OwnerPaper.words(text)).count
            isKnown = paper.kind.isKnown(by: text)
            self.seconds = seconds
        }

        /// Fewer than nine of ten words came back.
        var lostWords: Bool { found * 10 < paper.words.count * 9 }
        var line: String {
            "\(paper.kind.rawValue), \(paper.pose.rawValue): \(found) of \(paper.words.count) words, \(isKnown ? "known" : "not known"), "
                + "\(Int((seconds * 1_000).rounded())) ms"
        }
    }

    /// A paper that lies there as usual is known: else an ID or a password can be shown. The other poses are only worth a look, as is what was lost.
    static let unknown = "W1 a made-up paper is not known", lost = "W2 words of a made-up paper are lost"

    /// Reads all of them, one after the other; nil: stopped before the end, which says nothing.
    static func checks(reading read: @Sendable (OwnerPaper) async throws -> String,
                       stoppingWhen stop: @Sendable () -> Bool) async -> [OwnerReport.CheckResult] {
        var readings: [Reading] = [], unread: [String] = [], isStopped = false
        for paper in all {
            isStopped = stop()
            if isStopped { break }
            let begun = ContinuousClock.now
            do {
                readings.append(.init(paper, text: try await read(paper), seconds: begun.duration(to: .now) / .seconds(1)))
            } catch is CancellationError {
                isStopped = true
                break
            } catch {
                unread.append("\(paper.kind.rawValue), \(paper.pose.rawValue): not read")
            }
        }
        let missed = readings.filter { !$0.isKnown && $0.paper.pose.isUsual }, isWhole = !isStopped && !readings.isEmpty
        let why = isWhole ? nil : SelfCheckKind.Skip.stopped.rawValue, tried = "\(readings.count) of \(all.count) papers"
        return [
            .init(code: unknown, isFault: true, count: isWhole ? missed.count : nil, why: why, suggestions: [], seconds: nil,
                  how: missed.isEmpty ? nil : missed.map(\.line), tried: tried),
            .init(code: lost, isFault: false, count: isWhole ? readings.count(where: \.lostWords) + unread.count : nil, why: why, suggestions: [],
                  seconds: nil, how: readings.isEmpty && unread.isEmpty ? nil : readings.map(\.line) + unread, tried: tried),
        ]
    }
}
#endif
