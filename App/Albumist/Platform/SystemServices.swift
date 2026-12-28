import CoreLocation
import Foundation
import Network
import UIKit
import AlbumistCore

/// Network reachability for the iCloud rule and to tell "offline" from "throttled".
final class NetworkStatus: @unchecked Sendable {
    static let shared = NetworkStatus()

    private let monitor = NWPathMonitor()
    private struct State {
        var online = true
        var wifi = false
        /// iOS has said it once; before that, right after the app's start, „no Wi-Fi“ only means not asked yet.
        var known = false
    }

    private let state = LockedBox(State())

    private init() {
        monitor.pathUpdateHandler = { [state] path in
            let wifi = (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)) && !path.isExpensive
            state.value = State(online: path.status == .satisfied, wifi: wifi, known: true)
        }
        monitor.start(queue: DispatchQueue(label: "app.albumist.network"))
    }

    var isOnline: Bool { state.value.online }
    var isOnWiFi: Bool { state.value.wifi }

    /// Returns once iOS has said what the network is, usually within milliseconds, or after `limit`.
    func settled(within limit: Duration = .seconds(3)) async {
        let end = ContinuousClock.now + limit
        while !state.value.known, !Task.isCancelled {
            // It says nothing at all: nobody waits for it a second time.
            guard ContinuousClock.now < end else { return state.update { $0.known = true } }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
}

/// Reverse geocoding with Apple's geocoder. Results are cached per raster cell by the
/// core, so this is called once per area, not once per photo.
///
/// Note: `CLGeocoder` is deprecated in iOS 26 in favour of `MKReverseGeocodingRequest`.
/// It still works and returns the structured address fields Albumist needs. The successor lacks
/// the region, district, lake, sea and landmark that trip names and place keys use, so Albumist
/// stays with it for now (A79, decided 1.12.2026: docs/KNOWN_LIMITATIONS.md, docs/DECISIONS.md).
struct SystemGeocoder: ReverseGeocoding {
    func reverseGeocode(_ coordinate: GeoCoordinate, in language: TitleLanguage) async throws -> PlaceComponents? {
        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        do {
            let placemarks = try await geocoder.reverseGeocodeLocation(location, preferredLocale: Locale(identifier: language.rawValue))
            guard let p = placemarks.first else { return nil }
            return PlaceComponents(
                isoCountryCode: p.isoCountryCode,
                country: p.country,
                administrativeArea: p.administrativeArea,
                subAdministrativeArea: p.subAdministrativeArea,
                locality: p.locality,
                subLocality: p.subLocality,
                thoroughfare: p.thoroughfare,
                areaOfInterest: p.areasOfInterest?.first,
                inlandWater: p.inlandWater,
                ocean: p.ocean,
                timeZoneIdentifier: p.timeZone?.identifier
            )
        } catch let error as CLError {
            switch error.code {
            case .geocodeFoundNoResult, .geocodeFoundPartialResult: return nil
            case .network: throw NetworkStatus.shared.isOnline ? GeocodingError.rateLimited(retryAfter: nil) : GeocodingError.offline
            default: throw GeocodingError.failed
            }
        } catch {
            throw NetworkStatus.shared.isOnline ? GeocodingError.failed : GeocodingError.offline
        }
    }
}

/// Thermal state, Low Power Mode and battery decide whether analysis may continue.
final class DeviceConditions: AnalysisConditions, @unchecked Sendable {
    /// In the background Albumist only works while charging (speed-up 7).
    let isBackgroundRun: Bool

    init(isBackgroundRun: Bool = false) {
        self.isBackgroundRun = isBackgroundRun
    }

    /// The rules live in `DeviceState` (AlbumistCore, tested); this only reads the device.
    func pauseReason() async -> PauseReason? {
        await state().refinementPauseReason
    }

    func pace() async -> AnalysisPace {
        await state().appPace
    }

    /// The battery is read on the main thread at most every few seconds: asked before every
    /// photo, it would otherwise wait for the main thread each time while the UI is busy.
    private func state() async -> DeviceState {
        let info = ProcessInfo.processInfo
        let thermal = DeviceState.Thermal(rawValue: info.thermalState.rawValue) ?? .critical
        HeatLog.note(thermal)
        let battery: (level: Float, charging: Bool)
        if let cached = batteryCache.value, Date().timeIntervalSince(cached.read) < 5 {
            battery = (cached.level, cached.charging)
        } else {
            battery = await MainActor.run { () -> (Float, Bool) in
                UIDevice.current.isBatteryMonitoringEnabled = true
                let state = UIDevice.current.batteryState
                return (UIDevice.current.batteryLevel, state == .charging || state == .full)
            }
            batteryCache.value = (read: Date(), level: battery.level, charging: battery.charging)
        }
        return DeviceState(
            thermal: thermal,
            batteryLevel: battery.level >= 0 ? Double(battery.level) : nil,
            isCharging: battery.charging,
            isLowPowerMode: info.isLowPowerModeEnabled
        )
    }

    private let batteryCache = LockedBox<(read: Date, level: Float, charging: Bool)?>(nil)

    /// A night begins with the app's start: its first question waits for iOS' first word.
    func isOnWiFi() async -> Bool {
        await NetworkStatus.shared.settled()
        return NetworkStatus.shared.isOnWiFi
    }
}
