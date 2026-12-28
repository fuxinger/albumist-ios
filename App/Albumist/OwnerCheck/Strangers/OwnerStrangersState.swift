#if ALBUMIST_OWNER
import Foundation
import UIKit
import AlbumistCore

/// What the check of other people's libraries is doing, what stopped it, and how much is left.
extension OwnerStrangersStore {
    enum State: Equatable {
        /// No list is here.
        case none
        /// A list is here, and nothing runs.
        case ready
        /// Loads the pictures and looks at them; what it waits for.
        case asking(OwnerStrangersWait?)
        /// Works the libraries out, 0 to 1; what it waits for.
        case working(Double, OwnerStrangersWait?)
        /// The result waits to be handed on.
        case finished
    }

    enum Problem: Error, Equatable {
        case list(OwnerStrangers.Refusal)
        case offline
        /// The archive does not give what the list names.
        case refused
        /// Vision answers nothing on the screen either.
        case noAnswers
        case noSpace
        /// The inbox answered, but took nothing.
        case inbox
        case somethingElse
    }

    /// What the list holds and what is left of it.
    struct Size: Equatable, Sendable {
        var people = 0
        var photos = 0
        var answered = 0
        var bytesLeft = 0

        init(_ strangers: OwnerStrangers, without answered: Set<OwnerStrangers.Photo>) {
            people = strangers.libraries.count
            photos = strangers.photos
            for library in strangers.libraries {
                for (id, picture) in library.pictures {
                    if answered.contains(.init(library: library.id, id: id)) { self.answered += 1 } else { bytesLeft += picture.bytes }
                }
            }
        }

        var left: Int { photos - answered }
    }

    // MARK: Where it lies, and what it asks the iPhone

    nonisolated static var usualFolder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Albumist Strangers", isDirectory: true)
    }

    /// Each start of the app: once the list's time is over everything goes, also when nobody opens the page and no night comes.
    static func removeWhatIsOver() {
        Task.detached(priority: .utility) { OwnerStrangersKept(folder: usualFolder, seal: OwnerStrangersKey.inKeychain()).removeIfOver() }
    }

    static func iphone(_ model: AppModel) -> OwnerStrangersWait.Iphone {
        let power = OwnerFilms.iphone(isActive: true), battery = UIDevice.current.batteryLevel
        let isChecked = OwnerCheckStore.shared.isRunning || OwnerFilms.shared.isOpen || OwnerScreens.shared.isOpen || OwnerAlbums.shared.state != .resting
        return .init(analyses: model.analysis.isRunning, isChecked: isChecked, battery: battery < 0 ? nil : Double(battery), isOnPower: power.isOnPower,
                     savesPower: power.savesPower, isHot: power.isHot, isShort: power.isShort, isOnWiFi: NetworkStatus.shared.isOnWiFi)
    }

    static var app: OwnerReport.App {
        .init(version: AppInfo.version, commit: Bundle.main.object(forInfoDictionaryKey: "AlbumistCommit") as? String ?? "?", device: DeviceInfo.model,
              system: DeviceInfo.system, language: Locale.current.language.languageCode?.identifier ?? "?")
    }

    static func problem(_ error: any Error) -> Problem {
        if let problem = error as? Problem { return problem }
        let error = error as NSError, full = [CocoaError.fileWriteOutOfSpace.rawValue]
        return error.domain == NSCocoaErrorDomain && full.contains(error.code) || error.domain == NSPOSIXErrorDomain && error.code == Int(ENOSPC)
            ? .noSpace : .somethingElse
    }
}
#endif
