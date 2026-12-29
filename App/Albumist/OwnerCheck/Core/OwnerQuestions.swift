#if ALBUMIST_OWNER
import Foundation
import AlbumistCore

/// What no test can tell (E30-164): whether the sound fits, whether a film is beautiful, whether Siri understands the sentence, whether a trip
/// was one. At most ten short questions, „Stimmt“ or „Stimmt nicht“; the answers go with the next report, a trip as its number.
struct OwnerQuestion: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case trip, sound, beauty, siri
    }

    var kind: Kind
    /// Which trip; it stays on the iPhone.
    var trip: String?

    var id: String { trip.map { "\(kind.rawValue) \($0)" } ?? kind.rawValue }
}

struct OwnerAnswers: Codable, Equatable, Sendable {
    struct Answer: Codable, Equatable, Sendable {
        var question: OwnerQuestion
        var isRight: Bool
        var build: String
    }

    private(set) var answers: [Answer] = []

    static let most = 10

    init() {}
    init(_ data: Data?) { self = data.flatMap { try? JSONDecoder().decode(OwnerAnswers.self, from: $0) } ?? .init() }

    mutating func answer(_ question: OwnerQuestion, _ isRight: Bool, build: String) {
        answers.removeAll { $0.question == question }
        answers.append(.init(question: question, isRight: isRight, build: build))
    }

    /// The questions of `build`, those answered in it left out. A trip is asked about once, the most doubtful first: the shortest, then the
    /// one with the fewest photos. What was not right is asked again in the next build, but not a trip: taking it apart is his.
    func questions(trips: [AlbumProposal], hasFilm: Bool, build: String) -> [OwnerQuestion] {
        let asked = answers.filter { $0.build == build }.count
        let always: [OwnerQuestion] = hasFilm ? [.init(kind: .sound), .init(kind: .beauty), .init(kind: .siri)] : []
        let open = always.filter { question in !answers.contains { $0.question == question && ($0.isRight || $0.build == build) } }
        let known = Set(answers.compactMap(\.question.trip))
        func length(_ trip: AlbumProposal) -> TimeInterval { trip.dateRange?.duration ?? 0 }
        let doubtful = trips.filter { $0.kind == .trip && !known.contains($0.id.rawValue) }.sorted {
            (length($0), $0.assetIDs.count, $0.id.rawValue) < (length($1), $1.assetIDs.count, $1.id.rawValue)
        }
        let room = max(Self.most - asked, 0)
        return Array((open + doubtful.prefix(max(room - open.count, 0)).map { .init(kind: .trip, trip: $0.id.rawValue) }).prefix(room))
    }

    static let code = "H1 he says it is not right"

    /// One line: how many answers there are and which were „Stimmt nicht“; nil: none.
    func check(_ numbers: OwnerNumbers) -> OwnerReport.CheckResult? {
        guard !answers.isEmpty else { return nil }
        let wrong = answers.filter { !$0.isRight }
        let suggestions = wrong.compactMap { $0.question.trip.flatMap { numbers.number(of: AlbumistID($0)) } }.sorted()
        let other = OwnerQuestion.Kind.allCases.filter { kind in kind != .trip && wrong.contains { $0.question.kind == kind } }.map(\.rawValue)
        return .init(code: Self.code, isFault: false, count: wrong.count, why: nil, suggestions: suggestions, seconds: nil,
                     how: other.isEmpty ? nil : other, tried: "\(answers.count) answers")
    }
}
#endif
