#if ALBUMIST_OWNER
import Foundation
import Observation
import UIKit
import AlbumistCore
import AlbumistMap

/// The landscape on this iPhone and which ground the sample film stands on (A244), only in Fuchs' own builds (`ALBUMIST_OWNER`,
/// `.github/hidden-switches.json`). The app brings no landscape: he picks the file himself in „Dateien“.
@MainActor @Observable
final class OwnWorldStore {
    static let shared = OwnWorldStore()

    /// Whether this run of the app has it at all.
    static var isOffered: Bool { !(UITestSupport.isRunning || Purchases.hostsUnitTests) }

    private(set) var package: OwnWorldPackage?
    private(set) var isLoading = false
    private(set) var problem: OwnWorldShelf.Problem?
    /// The ground he chose; it counts for the next film, never for one that plays.
    var chosen: OwnWorldLook { didSet { defaults.set(chosen.rawValue, forKey: Self.key) } }

    @ObservationIgnored private let shelf: OwnWorldShelf
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "ownWorld.look"
    /// How the film may end in the landscape's photos (`findLandings`).
    @ObservationIgnored private var landings: LandingResults?

    /// `folder`, `defaults`: the tests' own.
    init(folder: URL? = nil, defaults: UserDefaults = .standard) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        shelf = OwnWorldShelf(folder: folder ?? support.appendingPathComponent("Albumist Own World", isDirectory: true))
        self.defaults = defaults
        chosen = defaults.string(forKey: Self.key).flatMap(OwnWorldLook.init) ?? .own
        package = shelf.package()
    }

    /// What can show: without the landscape only Apple's map, and the wide view only from an edition that has it.
    func canShow(_ look: OwnWorldLook) -> Bool {
        switch look {
        case .apple: true
        case .own: package != nil
        case .wide: package?.hasWideView == true
        }
    }

    var look: OwnWorldLook { canShow(chosen) ? chosen : .apple }

    /// Takes the landscape out of the file he picked: all of it, or none, and then the one before stays.
    func load(_ file: URL) async {
        guard !isLoading else { return }
        (isLoading, problem) = (true, nil)
        defer { isLoading = false }
        do {
            package = try await Self.taken(file, to: shelf)
            landings = nil
            shelf.forgetLandings()
            await findLandings()
        } catch {
            problem = error as? OwnWorldShelf.Problem ?? .notStored
        }
    }

    /// The picker was closed with an error of its own.
    func couldNotPick() { problem = .notStored }

    func remove() {
        landings = nil
        shelf.remove()
        (package, problem) = (nil, nil)
    }

    @concurrent
    nonisolated private static func taken(_ file: URL, to shelf: OwnWorldShelf) async throws -> OwnWorldPackage {
        let isLent = file.startAccessingSecurityScopedResource()
        defer { if isLent { file.stopAccessingSecurityScopedResource() } }
        // One that is only in iCloud Drive comes down first.
        var problem: NSError?, taken: Result<OwnWorldPackage, OwnWorldShelf.Problem> = .failure(.notStored)
        NSFileCoordinator().coordinate(readingItemAt: file, options: .withoutChanges, error: &problem) { place in
            do throws(OwnWorldShelf.Problem) { taken = .success(try shelf.load(place)) } catch { taken = .failure(error) }
        }
        let package = try taken.get()
        // He has the file; the iPhone's backup needs no copy of it.
        var folder = shelf.folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        return package
    }

    /// The page opens: what the landscape's loading did not come to (the app was closed meanwhile, or the rules are others) is made up for.
    func prepare() async {
        guard !isLoading, landings == nil, package != nil else { return }
        isLoading = true
        defer { isLoading = false }
        await findLandings()
    }

    /// How the film may end in the photos (A272): once for each landscape, as a part of its loading, so never while a film flies.
    private func findLandings() async {
        guard let package else { return }
        let finder = OwnWorldLandings(files: shelf.files(of: package), ready: shelf.network, reveals: shelf.reveals)
        guard finder.isOffered else { return }
        if let known = shelf.landings() { return landings = known }
        let found = await finder.results(package)
        // Broken off: the next time begins anew.
        guard !Task.isCancelled else { return }
        landings = found
        // An iPhone short of room or memory may manage the network the next time.
        if found.problem != .noNetwork { shelf.keep(found) }
    }

    /// The sample trip as a film on the ground that shows (`FilmRequest.ownSample`).
    func film() async -> FilmRequest {
        let trip = package?.trip ?? .sample, title = package?.place ?? "Bora Bora", photos = await photos(of: trip)
        guard look != .apple, let package else { return .ownSample(trip, title: title, photos: photos) }
        let files = shelf.files(of: package)
        var page: TravelBookRequest.OwnPage?
        if let above = package.above { page = { sheet in await files.page(above, on: sheet) } }
        var request = FilmRequest.ownSample(trip, title: title, photos: photos, page: page)
        request.ownWorld = OwnWorld.Asked(look: look, number: package.number, files: files, photos: package.photos, landings: landings, reveals: shelf.reveals)
        return request
    }

    /// The landscape's own photos (CC0), by stop.
    private func photos(of trip: OwnWorldTrip) async -> [[UIImage]] {
        guard let package else { return [] }
        let files = shelf.files(of: package)
        return await Self.pictures(package.photos, from: files, stops: trip.places.count)
    }

    @concurrent
    nonisolated private static func pictures(_ photos: [OwnWorldPhoto], from files: OwnWorldFiles, stops: Int) async -> [[UIImage]] {
        (0..<stops).map { stop in
            photos.filter { $0.stop == stop }.compactMap { files.bytes(of: $0.file).flatMap { UIImage(data: $0)?.preparingForDisplay() } }
        }
    }
}
#endif
