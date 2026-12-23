import Foundation
import UIKit
import AlbumistCore
import AlbumistEngine

/// The overnight runs for the diagnostic report (Z491): when Albumist asked iOS for one, whether it came, how long it had and
/// what it left open. Kept across launches in `UserDefaults`; times, counts and reasons only (`NightRunLog`).
enum NightRunStore {
    private static let key = "diagnostics.nightRun"
    private static let askedKey = "diagnostics.nightRun.asked"
    private static let refusalKey = "diagnostics.nightRun.refusal"

    @MainActor
    static var log: NightRunLog {
        guard let data = UserDefaults.standard.data(forKey: key),
              let log = try? JSONDecoder().decode(NightRunLog.self, from: data) else { return NightRunLog() }
        return log
    }

    @MainActor
    private static func update(_ change: (inout NightRunLog) -> Void) {
        var current = log
        change(&current)
        if let data = try? JSONEncoder().encode(current) { UserDefaults.standard.set(data, forKey: key) }
    }

    /// Written as the run begins: one that iOS ends together with the app shows as "no end".
    @MainActor
    static func begin() { update { $0.begin(at: Date()) } }

    @MainActor
    static func pass(_ report: AnalysisPipeline.Report) {
        update {
            $0.pass(lookups: report.onlineRequests, throttled: report.placesThrottled, open: report.placesPendingOnline,
                    answeredWithoutTown: report.placesAnsweredWithoutTown, stopped: report.pausedBecause?.rawValue)
        }
    }

    @MainActor
    static func end(succeeded: Bool, heldByPause: Bool) {
        update { $0.end(at: Date(), succeeded: succeeded, heldByPause: heldByPause, device: BackgroundRunLog.deviceState()) }
    }

    /// Albumist asked iOS for the next night run; `refusal`: iOS did not take the request. From a background queue, so each
    /// under its own key.
    nonisolated static func asked(refusal: String?) {
        UserDefaults.standard.set(Date(), forKey: askedKey)
        UserDefaults.standard.set(refusal, forKey: refusalKey)
    }

    @MainActor
    static func reportLines() -> [String] {
        let iso = ISO8601DateFormatter()
        let asked = (UserDefaults.standard.object(forKey: askedKey) as? Date).map { iso.string(from: $0) } ?? "never"
        let refusal = UserDefaults.standard.string(forKey: refusalKey) ?? "no"
        let refresh = switch UIApplication.shared.backgroundRefreshStatus {
        case .available: "on"
        case .denied: "off"
        case .restricted: "restricted"
        @unknown default: "unknown"
        }
        return ["night run asked for \(asked), refused \(refusal), background app refresh \(refresh)"]
            + log.lines { iso.string(from: $0) }
    }
}
