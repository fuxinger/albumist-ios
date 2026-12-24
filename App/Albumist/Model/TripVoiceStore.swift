import Foundation
import AlbumistCore
import AlbumistMap

/// How often Siri, Shortcuts and the iPhone's search opened a trip or a film (A217): only numbers, only for the diagnosis
/// (`TripVoiceUse.report`), in the user defaults of this iPhone.
@MainActor
final class TripVoiceStore {
    static let shared = TripVoiceStore()

    private static let key = "tripVoice.use"

    private(set) var use: TripVoiceUse {
        didSet { if let data = try? JSONEncoder().encode(use) { UserDefaults.standard.set(data, forKey: Self.key) } }
    }

    private init() {
        use = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(TripVoiceUse.self, from: $0) } ?? TripVoiceUse()
    }

    func opened(film: Bool) { use.opened(film: film) }
    func refused(_ refusal: TripVoice.Refusal) { use.refused(refusal) }
}
