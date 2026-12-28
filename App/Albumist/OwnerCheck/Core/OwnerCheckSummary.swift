#if ALBUMIST_OWNER
import Foundation

/// What the page of the big self-test says after a pass: numbers only, kept in the user defaults until the next one.
struct OwnerCheckSummary: Codable, Equatable {
    var made: Date
    /// The app's version and build that looked.
    var version: String
    var photos: Int
    /// Rules looked at, and those not looked at.
    var looked: Int
    var notLooked: Int
    /// Rules that are broken, by their code, with how often; what is only worth a look is not in here.
    var faults: [String: Int]
    var worthALook: Int
    var seconds: Double
    /// The size of the encrypted report.
    var bytes: Int
    /// Not all of it was looked at, for want of memory; nil: it was not, or nobody asked yet.
    var wasShort: Bool?

    init(_ report: OwnerReport, seconds: Double, bytes: Int, wasShort: Bool = false) {
        made = report.made
        version = report.app.version
        photos = report.library.assets.count
        looked = report.checks.count { $0.count != nil }
        notLooked = report.checks.count - looked
        let found = report.checks.filter { ($0.count ?? 0) > 0 }
        faults = Dictionary(found.filter(\.isFault).map { ($0.code, $0.count ?? 0) }, uniquingKeysWith: +)
        worthALook = found.count { !$0.isFault }
        self.seconds = seconds
        self.bytes = bytes
        self.wasShort = wasShort ? true : nil
    }
}
#endif
