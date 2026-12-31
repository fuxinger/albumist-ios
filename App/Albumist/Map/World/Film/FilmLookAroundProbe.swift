import MapKit
import AlbumistCore
import AlbumistMap

/// MainActor-isolated, cancellation-safe 3D Flyover / LookAround probe (`<= 650 ms` hard wall-clock budget, explicit
/// `MKLookAroundSceneRequest.cancel()`, timeouts excluded from cache (`K1`), selective urban showcase picking (`O3`)).
@MainActor
enum FilmLookAroundProbe {
    private enum Outcome: Sendable {
        case available
        case unavailable
        case timedOut
    }

    private static var cache: [String: Bool] = [:]
    static let hardTimeout: Duration = .milliseconds(650)

    private static func key(for coordinate: GeoCoordinate) -> String {
        String(format: "%.3f,%.3f", coordinate.latitude, coordinate.longitude)
    }

    /// Selects at most 1–2 showcase stops for close-up 3D orbit (`O3`), keeping rural intermediate stops and the final
    /// stop before a multi-stop regional `.rise` at smooth skyline height so VectorKit VRAM tiles do not thrash.
    static func candidateIndices(
        stops: [TripFlight.Stop],
        passing: Set<Int>,
        highlight: Int?
    ) -> [Int] {
        let landings = stops.indices.filter { !passing.contains($0) }
        guard !landings.isEmpty else { return [] }
        if stops.count <= 3 {
            return Array(landings.prefix(2))
        }
        let nonFinal = landings.filter { $0 < stops.count - 1 }
        var picked: [Int] = []
        if let highlight, nonFinal.contains(highlight) {
            picked.append(highlight)
        }
        if picked.isEmpty, let mid = nonFinal.dropFirst().first ?? nonFinal.first {
            picked.append(mid)
        }
        return Array(picked.prefix(1))
    }

    static func enrich(
        stops: [TripFlight.Stop],
        passing: Set<Int>,
        highlight: Int?,
        enabled: Bool
    ) async -> [TripFlight.Stop] {
        // Known already (the Mac proof's trip): nothing to ask.
        guard enabled, !stops.isEmpty, !stops.contains(where: \.hasDetailed3D) else { return stops }
        let candidates = candidateIndices(stops: stops, passing: passing, highlight: highlight)
        guard !candidates.isEmpty else { return stops }

        var detailed: Set<Int> = []
        for index in candidates {
            guard !Task.isCancelled else { break }
            let target = stops[index].focusCoordinate
            let cacheKey = key(for: target)
            if let cached = cache[cacheKey] {
                if cached { detailed.insert(index) }
                continue
            }
            switch await probeSingleWithHardTimeout(target) {
            case .available:
                cache[cacheKey] = true
                detailed.insert(index)
            case .unavailable:
                cache[cacheKey] = false
            case .timedOut:
                break
            }
        }
        guard !detailed.isEmpty else { return stops }
        return stops.enumerated().map { idx, stop in
            var copy = stop
            copy.hasDetailed3D = detailed.contains(idx)
            return copy
        }
    }

    private static func probeSingleWithHardTimeout(_ coordinate: GeoCoordinate) async -> Outcome {
        guard coordinate.isPlausible else { return .unavailable }
        // The exact place, on purpose (Fuchs 21.12.2026: „Nein, er soll schon genau sein. Wird später evtl gebaucht“); only
        // the coordinate goes to Apple's Look Around service, never a photo or a name (docs/PRIVACY.md, second check B2).
        let cl = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let request = MKLookAroundSceneRequest(coordinate: cl)
        let answer = FilmFirstAnswer<Outcome>()
        return await withCheckedContinuation { continuation in
            answer.wait(continuation)
            // An error (offline, Apple's server) is no answer: only a place without a scene is remembered as such (K1).
            request.getSceneWithCompletionHandler { scene, error in
                answer.give(scene != nil ? .available : error == nil ? .unavailable : .timedOut)
            }
            Task { @MainActor in
                try? await Task.sleep(for: hardTimeout)
                // The time limit really ends the request: a cancelled Swift task does not reach Apple's completion
                // handler (second check M6).
                if answer.give(.timedOut) { request.cancel() }
            }
        }
    }
}
