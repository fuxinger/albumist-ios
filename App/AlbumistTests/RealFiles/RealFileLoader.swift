import CryptoKit
import Foundation
import ImageIO
import Testing
import AlbumistCore

/// Loads the real files of A140 from their sources, one after the other, and checks each against its SHA-256.
///
/// A pause per host (1.5 s, as the loader on the Oracle server keeps for Wikimedia) and one more try after „too many“
/// (429 or 503, waiting what the host asks, at most 60 s). The name it sends has no person and no address in it: contact
/// data only with Fuchs' word (A140). A file whose checksum or size differs from the list is an issue: its source
/// changed it, and it is not used.
final class RealFileLoader {
    private let session: URLSession
    private var lastLoad: [String: Date] = [:]
    static let pause: TimeInterval = 1.5

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 600
        configuration.httpAdditionalHeaders = ["User-Agent": "AlbumistTests/1.0 (A140 Mac proof)"]
        session = URLSession(configuration: configuration)
    }

    /// The file in `folder`, checked; `nil` when it could not be loaded or is not the file of the list.
    func load(_ file: RealFile, index: Int, into folder: URL) async -> URL? {
        guard let url = file.url else { return nil }
        let started = Date()
        for attempt in 1...2 {
            await waitForTurn(file.host)
            do {
                let (temporary, response) = try await session.download(for: URLRequest(url: url))
                let answer = response as? HTTPURLResponse
                let status = answer?.statusCode ?? 0
                if status == 429 || status == 503, attempt == 1 {
                    let wait = min(60, Double(answer?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 10)
                    print("A140_LOAD i=\(index) host=\(file.host) status=\(status) retry_after=\(Int(wait))")
                    try? await Task.sleep(for: .seconds(wait))
                    continue
                }
                guard status == 200 else {
                    print("A140_LOAD i=\(index) host=\(file.host) status=\(status)")
                    return nil
                }
                let local = folder.appendingPathComponent("\(index).\(file.ending)")
                try FileManager.default.moveItem(at: temporary, to: local)
                return check(local, file: file, index: index, started: started)
            } catch {
                let failure = error as NSError
                print("A140_LOAD i=\(index) host=\(file.host) attempt=\(attempt) error=\(failure.domain)/\(failure.code)")
            }
        }
        return nil
    }

    private func check(_ local: URL, file: RealFile, index: Int, started: Date) -> URL? {
        guard let data = try? Data(contentsOf: local, options: .mappedIfSafe) else { return nil }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let same = digest == file.sha256 && data.count == file.bytes
        print("A140_LOAD i=\(index) kind=\(file.kind.rawValue) host=\(file.host) mb=\(file.bytes / 1_048_576) "
              + "seconds=\(RealFilesProofTests.seconds(since: started)) checksum_ok=\(same)")
        #expect(same, "File \(index) is not the file of the list (checksum or size): its source changed it")
        return same ? local : nil
    }

    private func waitForTurn(_ host: String) async {
        if let last = lastLoad[host] {
            let wait = Self.pause - Date().timeIntervalSince(last)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        }
        lastLoad[host] = Date()
    }
}

/// What the file itself says, read with ImageIO before Photos sees it: its size in pixels, its time and its place.
struct RealFileFacts: Sendable {
    var size = "-"
    var time: Date?
    /// The EXIF offset of the time (`OffsetTimeOriginal`, such as „+02:00“), when the file has one.
    var zone: String?
    var place: GeoCoordinate?

    var hasTimeAndPlace: Bool { time != nil && place != nil }

    static func read(_ url: URL) -> RealFileFacts {
        var facts = RealFileFacts()
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else { return facts }
        if let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
           let height = properties[kCGImagePropertyPixelHeight as String] as? Int {
            facts.size = "\(width)x\(height)"
        }
        let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        facts.zone = exif[kCGImagePropertyExifOffsetTimeOriginal as String] as? String
        if let text = exif[kCGImagePropertyExifDateTimeOriginal as String] as? String {
            facts.time = time(text, zone: facts.zone)
        }
        let gps = properties[kCGImagePropertyGPSDictionary as String] as? [String: Any] ?? [:]
        if let latitude = gps[kCGImagePropertyGPSLatitude as String] as? Double,
           let longitude = gps[kCGImagePropertyGPSLongitude as String] as? Double {
            let south = gps[kCGImagePropertyGPSLatitudeRef as String] as? String == "S"
            let west = gps[kCGImagePropertyGPSLongitudeRef as String] as? String == "W"
            facts.place = GeoCoordinate(latitude: south ? -latitude : latitude, longitude: west ? -longitude : longitude)
        }
        return facts
    }

    /// The EXIF time („2021:07:27 20:44:23“) on the clock of its offset, or, without one, on the simulator's clock.
    static func time(_ text: String, zone: String?) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        formatter.timeZone = zone.flatMap { offset($0) } ?? .current
        return formatter.date(from: text)
    }

    /// „+02:00“ is a zone two hours ahead of UTC, „-05:30“ five and a half behind.
    static func offset(_ text: String) -> TimeZone? {
        guard let sign = text.first, sign == "+" || sign == "-" else { return nil }
        let parts = text.dropFirst().split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return TimeZone(secondsFromGMT: (parts[0] * 3_600 + parts[1] * 60) * (sign == "-" ? -1 : 1))
    }
}
