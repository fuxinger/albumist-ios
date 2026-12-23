import SwiftUI
import UIKit
import AlbumistCore

/// What the moment and this iPhone's screen allow of a photo's own light (`PhotoLight`, A194): the low power mode, heat, and
/// how much brighter than white the screen gets. Every bright photo on screen follows a change at once (`BrightCopy`).
@MainActor
@Observable
final class PhotoLightNow {
    static let shared = PhotoLightNow()

    private(set) var lowPower = false
    /// `serious` or worse: iOS dims the screen then, and Albumist helps it cool down.
    private(set) var hot = false
    /// The tests' screen; nil: the iPhone's own.
    private var givenHeadroom: Double?
    @ObservationIgnored private var foundHeadroom: Double?

    private init() {
        read()
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { PhotoLightNow.shared.read() }
            }
        }
    }

    /// How many times brighter than white the screen shows a photo at most: 8 on the iPhones Albumist is made for, 1 on one
    /// without HDR (iPhone SE). It belongs to the screen, not to the moment, so it is asked once a window is there.
    var screenHeadroom: Double {
        if let givenHeadroom { return givenHeadroom }
        if let foundHeadroom { return foundHeadroom }
        let screens = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }
        guard let screen = screens.first else { return 1 }
        let headroom = Double(screen.potentialEDRHeadroom)
        foundHeadroom = headroom
        return headroom
    }

    func conditions(contrast: ColorSchemeContrast) -> PhotoLight.Conditions {
        PhotoLight.Conditions(increasedContrast: contrast == .increased, lowPower: lowPower, hot: hot)
    }

    /// The light photos show at this place now, the most of it: what words and signs over them have to stand up to
    /// (`PhotoLight.veil`). Always `.standard` on a screen without HDR.
    func light(at place: PhotoPlace, contrast: ColorSchemeContrast) -> PhotoLight {
        screenHeadroom > 1 ? PhotoLight.shown(at: place, conditions(contrast: contrast)) : .standard
    }

    private func read() {
        let info = ProcessInfo.processInfo
        set(lowPower: info.isLowPowerModeEnabled, hot: info.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue)
    }

    /// Only a real change redraws the photos.
    private func set(lowPower: Bool, hot: Bool) {
        let before = self.lowPower || self.hot
        if self.lowPower != lowPower { self.lowPower = lowPower }
        if self.hot != hot { self.hot = hot }
        let after = lowPower || hot
        if before != after { BrightCopies.shared.turned(to: after ? .standard : .full) }
    }

    /// For the tests: another screen and moment, until `useOwn`.
    func give(headroom: Double, lowPower: Bool = false, hot: Bool = false) {
        givenHeadroom = headroom
        set(lowPower: lowPower, hot: hot)
    }

    /// The iPhone's own screen and moment again.
    func useOwn() {
        givenHeadroom = nil
        read()
    }
}

extension EnvironmentValues {
    /// Where the photo inside shows, as far as its light goes; nil: a cover or a thumbnail as wide as it is drawn.
    @Entry var photoPlace: PhotoPlace?
}
