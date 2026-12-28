#if ALBUMIST_OWNER
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Loads the strangers' pictures piece by piece into memory, never into a file, and has each looked at (A243). What has its answer is kept at once,
/// so that a check that was interrupted goes on without loading it again.
struct OwnerStrangersAsk: Sendable {
    enum End: String, Equatable, Sendable {
        case whole
        /// The internet did not answer for a while.
        case offline
        /// The archive does not give what the list names.
        case refused
        /// Vision answers nothing at all just now, as iOS has it for an app behind others.
        case noAnswers
    }

    /// Takes a request and gives what came with its status, or throws.
    typealias Loader = @Sendable (URLRequest) async throws -> OwnerStrangersNetwork.Answer
    /// Looks at one picture. `OwnerStrangersAnswer.Problem.unreadable` is an answer; what it throws says nothing about the picture.
    typealias Eyes = @Sendable (Data, OwnerStrangers.Photo) async throws -> OwnerStrangersAnswer

    var strangers: OwnerStrangers
    var load: Loader
    var look: Eyes
    /// Returns when the work may go on (`OwnerStrangersWait`).
    var isReady: @Sendable () async throws -> Void = {}
    var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    /// Whether Vision answers anything just now, asked about a picture that is none of the strangers' and never fails: only then an error is the
    /// picture's own.
    var sees: @Sendable () async -> Bool = { true }
    /// So many pictures at the same time, as the analysis has it.
    var lanes = 4

    /// After so many errors of Vision in a row it is asked whether it answers at all.
    static let most = 12
    /// So many pictures that are not the list's, and not one that is: another archive lies there now.
    static let others = 40
    /// How long it waits before it asks the internet again, seconds: about ten minutes in all.
    static let waits = [2, 5, 10, 20, 40, 60, 90, 120, 120, 120]

    enum Event: Sendable {
        case loaded(bytes: Int)
        case answered(OwnerStrangersAnswer)
    }

    private struct Waiting: Sendable {
        var photo: OwnerStrangers.Photo
        var picture: OwnerStrangers.Picture
        var piece: OwnerStrangers.Piece
        var loaded: Data
    }

    private enum Step: Sendable {
        case loaded(OwnerStrangers.Piece, Data)
        case ended(End)
        case answered(OwnerStrangersAnswer)
        case failed(OwnerStrangers.Photo, OwnerStrangersAnswer.Problem)
    }

    /// Asks about everything that is not in `answered`; `keep` hears of each answer before the next one begins, and ends it all when it throws.
    /// A picture that did not come right, or that Vision had an error with, gets a second try at the end, then says why it has no answer.
    func run(without answered: Set<OwnerStrangers.Photo>, keep: @Sendable (Event) async throws -> Void) async throws -> End {
        var done = answered
        let first = try await round(&done, isLast: false, keep: keep)
        guard first == .whole else { return first }
        return try await round(&done, isLast: true, keep: keep)
    }

    /// What went wrong so far in one round.
    private struct Faults {
        var inARow = 0
        var others = 0
        /// One picture of the list came as it should.
        var hasRight = false
    }

    private func round(_ done: inout Set<OwnerStrangers.Photo>, isLast: Bool, keep: @Sendable (Event) async throws -> Void) async throws -> End {
        var pieces = strangers.pieces(without: done)[...], waiting: [Waiting] = [], looking = 0, isLoading = false, faults = Faults()
        let isFirst = done.isEmpty
        return try await withThrowingTaskGroup(of: Step.self) { group in
            // Whatever ends it, nothing goes on behind it.
            defer { group.cancelAll() }
            while true {
                try await isReady()
                // The next piece comes while this one is looked at; no more than two are in memory.
                if !isLoading, waiting.count < 20, let piece = pieces.popFirst() {
                    isLoading = true
                    group.addTask { try await loaded(piece) }
                }
                while looking < lanes, let next = waiting.popLast() {
                    looking += 1
                    group.addTask { try await answer(next) }
                }
                guard let step = try await group.next() else { return isFirst && faults.others > 0 && !faults.hasRight ? .refused : .whole }
                switch step {
                case .loaded(let piece, let data):
                    isLoading = false
                    // Taken from its end: turned around, they are asked as they lie in the archive.
                    waiting = piece.pictures.reversed().map { Waiting(photo: $0.photo, picture: $0.picture, piece: piece, loaded: data) } + waiting
                    try await keep(.loaded(bytes: data.count))
                case .ended(let end): return end
                case .answered(let answer):
                    looking -= 1
                    (faults.inARow, faults.hasRight) = (0, true)
                    try await keep(.answered(answer))
                    done.insert(answer.photo)
                case .failed(let photo, let problem):
                    looking -= 1
                    if let end = try await judged(problem, &faults, isLast: isLast) { return end }
                    guard isLast else { continue }
                    try await keep(.answered(.init(photo: photo, problem: problem)))
                    done.insert(photo)
                }
            }
        }
    }

    /// Whether an error is the picture's own (nil), or ends it all: another archive, or Vision that answers nothing just now.
    private func judged(_ problem: OwnerStrangersAnswer.Problem, _ faults: inout Faults, isLast: Bool) async throws -> End? {
        if problem == .wrongPicture {
            faults.others += 1
            return faults.others >= Self.others && !faults.hasRight ? .refused : nil
        }
        (faults.inARow, faults.hasRight) = (faults.inARow + 1, true)
        // Before a picture is given up it is always asked.
        guard isLast || faults.inARow >= Self.most else { return nil }
        guard await sees() else {
            try Task.checkCancellation()
            return .noAnswers
        }
        faults.inARow = 0
        return nil
    }

    private func answer(_ one: Waiting) async throws -> Step {
        guard let picture = strangers.picture(one.picture, in: one.piece, one.loaded) else { return .failed(one.photo, .wrongPicture) }
        do { return .answered(try await look(picture, one.photo).finite) } catch {
            // Stopped meanwhile: no answer.
            try Task.checkCancellation()
            return .failed(one.photo, .noAnswer)
        }
    }

    private func loaded(_ piece: OwnerStrangers.Piece) async throws -> Step {
        let request = strangers.request(for: piece)
        for wait in Self.waits {
            var pause = wait
            do {
                let answer = try await load(request)
                switch answer.status {
                case 206:
                    guard answer.data.count == piece.end - piece.from, answer.range?.hasPrefix("bytes \(piece.from)-\(piece.end - 1)/") == true
                    else { return .ended(.refused) }
                    return .loaded(piece, answer.data)
                case 408, 429, 500...599: pause = max(wait, min(answer.wait ?? 0, 600))
                default: return .ended(.refused)
                }
            } catch { try Task.checkCancellation() }
            try await sleep(.seconds(pause))
            try await isReady()
        }
        return .ended(.offline)
    }
}

/// The way to the strangers' pictures: takes only the piece that was asked for. An answer with the whole archive ends before its content comes.
/// Keeps nothing on the iPhone, no cache and no cookies.
enum OwnerStrangersNetwork {
    struct Answer: Sendable {
        var status: Int
        var data = Data()
        /// `Content-Range`.
        var range: String?
        /// `Retry-After`, seconds.
        var wait: Int?
    }

    /// In place of a status: more came than was asked for, and it was cut off.
    static let tooMuch = -1

    /// `configuration`: the tests' own.
    static func loader(_ configuration: URLSessionConfiguration = .ephemeral) -> OwnerStrangersAsk.Loader {
        configuration.timeoutIntervalForResource = 600
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        return { request in
            let one = One(request)
            let session = URLSession(configuration: configuration, delegate: one, delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            let task = session.dataTask(with: request)
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    one.begin(continuation)
                    task.resume()
                }
            } onCancel: { task.cancel() }
        }
    }

    /// The archive's address leads on to where it lies: the same request there, only encrypted; nil: not followed.
    static func leadsOn(to place: URL?, from request: URLRequest) -> URLRequest? {
        guard let place, place.scheme == "https" else { return nil }
        var next = request
        next.url = place
        return next
    }

    /// One request and what comes of it. Its session calls it on one queue, one call after the other; the lock is for `begin`, which may come
    /// after the end when the task was stopped before it started.
    private final class One: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let request: URLRequest
        private let lock = NSLock()
        /// No more than what was asked for is ever kept in memory.
        private let most: Int
        private var continuation: CheckedContinuation<Answer, any Error>?
        private var answer: Answer?
        private var end: Result<Answer, any Error>?

        init(_ request: URLRequest) {
            self.request = request
            let ends = request.value(forHTTPHeaderField: "Range")?.dropFirst("bytes=".count).split(separator: "-").compactMap { Int($0) } ?? []
            most = ends.count == 2 ? ends[1] - ends[0] + 1 : 0
        }

        func begin(_ continuation: CheckedContinuation<Answer, any Error>) {
            let end = lock.withLock { () -> Result<Answer, any Error>? in
                if self.end == nil { self.continuation = continuation }
                return self.end
            }
            if let end { continuation.resume(with: end) }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(OwnerStrangersNetwork.leadsOn(to: newRequest.url, from: request))
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
            let http = response as? HTTPURLResponse
            var answer = Answer(status: http?.statusCode ?? 0, range: http?.value(forHTTPHeaderField: "Content-Range"),
                                wait: http?.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init))
            if answer.status == 206, response.expectedContentLength > Int64(most) { answer.status = OwnerStrangersNetwork.tooMuch }
            lock.withLock { self.answer = answer }
            completionHandler(answer.status == 206 ? .allow : .cancel)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            let isTooMuch = lock.withLock { () -> Bool in
                guard let now = answer, now.status == 206 else { return false }
                if now.data.count + data.count <= most { answer?.data.append(data) } else { answer = Answer(status: OwnerStrangersNetwork.tooMuch) }
                return answer?.status != 206
            }
            if isTooMuch { dataTask.cancel() }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
            let (continuation, end) = lock.withLock { () -> (CheckedContinuation<Answer, any Error>?, Result<Answer, any Error>) in
                defer { self.continuation = nil }
                // Turned away above: its status is the answer. A piece that broke off is none.
                let end: Result<Answer, any Error> = if let answer, answer.status != 206 || error == nil { .success(answer) } else {
                    .failure(error ?? URLError(.badServerResponse))
                }
                self.end = end
                return (self.continuation, end)
            }
            continuation?.resume(with: end)
        }
    }
}
#endif
