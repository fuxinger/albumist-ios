#if ALBUMIST_OWNER
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Where the big self-test sends its report (A226, E30-162): a folder at Oracle that takes files at this address and gives none back, not
/// even a list (a pre-authenticated request, „Permit object writes“), until the day it ends. The address is no part of the public code:
/// the upload stamps it into Fuchs' own builds (`AlbumistOwnerInbox` in Info.plist). A build without it only offers „Teilen“.
struct OwnerInbox: Equatable, Sendable {
    static let infoKey = "AlbumistOwnerInbox"
    /// Everything before a file's name, with the slash.
    let base: URL

    /// nil for anything that is not such an address: then nothing is ever sent.
    init?(_ text: String?) {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), let parts = URLComponents(string: text), let url = parts.url,
              parts.scheme == "https", let host = parts.host?.lowercased(), Self.hosts.contains(where: host.hasSuffix),
              parts.user == nil, parts.password == nil, parts.port == nil, parts.query == nil, parts.fragment == nil else { return nil }
        // /p/<secret>/n/<namespace>/b/<bucket>/o/
        let path = parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard path.count == 9, path[0].isEmpty, path[1] == "p", path[3] == "n", path[5] == "b", path[7] == "o", path[8].isEmpty,
              [path[2], path[4], path[6]].allSatisfy({ !$0.isEmpty }) else { return nil }
        base = url
    }

    /// Oracle's two forms of the address.
    private static let hosts = [".oraclecloud.com", ".customer-oci.com"]

    /// The name in the inbox says when it was made and by which build, and has a random end: a second report never takes the place of one
    /// that is there. Nothing in it is about the photos.
    /// `version`: as the app says it, „1.0 (125)“.
    static func name(made: Date, version: String, random: UInt64 = .random(in: .min ... .max)) -> String {
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.timeZone = TimeZone(secondsFromGMT: 0)
        time.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let number = String((version.split(separator: "(").last ?? "").filter { $0.isASCII && $0.isNumber }.prefix(12)), end = String(random, radix: 16)
        return "\(time.string(from: made))-b\(number.isEmpty ? "0" : number)-\(end).albumist"
    }

    func request(for name: String) -> URLRequest {
        var request = URLRequest(url: base.appendingPathComponent(name), cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 60)
        request.httpMethod = "PUT"
        request.allHTTPHeaderFields = ["Content-Type": "application/octet-stream"]
        request.httpShouldHandleCookies = false
        return request
    }

    enum Failure: Error, Codable, Equatable {
        case offline
        /// What the inbox answered: 404 when its address has ended or was withdrawn.
        case refused(Int)
        /// Not an encrypted report: never sent.
        case notEncrypted
    }

    /// Sends `file` and returns only when the inbox said it has it; everything else counts as not sent.
    func send(_ file: Data, named name: String, by carry: Carrier) async throws(Failure) {
        guard file.starts(with: Data(OwnerEnvelope.mark.utf8)) else { throw .notEncrypted }
        let status: Int
        do { status = try await carry(request(for: name), file) } catch { throw .offline }
        guard status == 200 else { throw .refused(status) }
    }

    /// Takes a request and its body and says what was answered.
    typealias Carrier = @Sendable (URLRequest, Data) async throws -> Int

    /// The way there. Keeps nothing on the iPhone, no cache and no cookies, and goes nowhere else: the report is for the inbox alone, and only
    /// its own answer counts. `configuration`: the tests' own.
    static func network(_ configuration: URLSessionConfiguration = .ephemeral) -> Carrier {
        // A line that only trickles ends too; the report waits then.
        configuration.timeoutIntervalForResource = 600
        return { request, body in
            let session = URLSession(configuration: configuration)
            defer { session.finishTasksAndInvalidate() }
            let (_, response) = try await session.upload(for: request, from: body, delegate: NoDetour())
            guard let response = response as? HTTPURLResponse, response.url == request.url else { throw URLError(.badServerResponse) }
            return response.statusCode
        }
    }

    /// Follows no redirection: that is the answer itself then, a refusal.
    private final class NoDetour: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
    }
}

/// When the big self-test runs and sends by itself: never before Fuchs tapped it once, then once for each new build, and never when he
/// switched it off. What did not arrive is sent again before anything new is made.
struct OwnerSending: Codable, Equatable {
    /// The switch „Von selbst senden“.
    var isOn = true
    /// He tapped „Alles prüfen und senden“ once.
    var hasBegun = false
    /// The version that was looked at last, by a tap or by itself.
    var checked: String?
    var sent: Sent?
    /// Why the report that waits is still here.
    var failure: OwnerInbox.Failure?

    struct Sent: Codable, Equatable {
        var date: Date
        var version: String
        var bytes: Int
    }

    /// Whether a report may go now: he tapped a button that says so, or it goes by itself. Asked when it is ready, not before: he may have
    /// switched it off meanwhile.
    func mayGo(asked: Bool) -> Bool { asked || goesByItself }
    var goesByItself: Bool { isOn && hasBegun }

    enum Next: Equatable { case nothing, sendAgain, check }

    /// What a night does in the app `version`.
    func next(version: String, hasReport: Bool) -> Next {
        guard goesByItself else { return .nothing }
        if checked != version { return .check }
        return hasReport ? .sendAgain : .nothing
    }
}
#endif
