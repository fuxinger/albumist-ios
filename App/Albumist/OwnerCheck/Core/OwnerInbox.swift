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

    /// Keeps nothing on the iPhone: no cache, no cookies.
    static let network: Carrier = { request, body in
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (_, response) = try await session.upload(for: request, from: body)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return response.statusCode
    }
}

/// When the big self-test runs and sends by itself: never before Fuchs tapped it once, then once for each new build, and never when he
/// switched it off. What did not arrive is sent again before anything new is made.
struct OwnerSending: Codable, Equatable {
    /// The switch „Von selbst senden“.
    var isOn = true
    /// He tapped „Jetzt alles prüfen und senden“ once.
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

    enum Next: Equatable { case nothing, sendAgain, check }

    /// What a night does in the app `version`.
    func next(version: String, hasReport: Bool) -> Next {
        guard isOn, hasBegun else { return .nothing }
        if checked != version { return .check }
        return hasReport ? .sendAgain : .nothing
    }
}
#endif
