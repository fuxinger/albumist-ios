import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// Frame clock, warm-up gate, background/manual pause state, soft-backdrop precomputation, and privacy-safe diagnostic
/// measurement (`FilmMeasurement`) for `CityDayFilmView` (`A6`, `H6`).
@MainActor @Observable
final class CityDayPlayer {
    private(set) var time = 0.0
    private(set) var isRunning = true
    private(set) var isFinished = false
    private(set) var isWarm = false
    /// Precomputed 112-px soft washes (`FilmPictureCut.soft`) keyed by photo index, avoiding dual live full-screen GPU
    /// blurs during crossfades.
    private(set) var soft: [Int: UIImage] = [:]

    @ObservationIgnored let baseFilm: CityDayFilm
    @ObservationIgnored let images: [Int: UIImage]
    @ObservationIgnored private(set) var measurement: FilmMeasurement
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var softTask: Task<Void, Never>?
    @ObservationIgnored private var lastNow: Double?
    @ObservationIgnored private var smoothFrames = 0
    @ObservationIgnored private var warmUp = 0.0
    @ObservationIgnored private var mapLoading = false
    @ObservationIgnored private var mapDrawn = false
    @ObservationIgnored private var loadFailures = 0
    @ObservationIgnored private var recorded = false
    @ObservationIgnored private var calmActive: Bool
    @ObservationIgnored var onFrame: (@MainActor (Double) -> Void)?
    #if DEBUG
    @ObservationIgnored var log: (@MainActor (String) -> Void)?
    @ObservationIgnored private var proofEpoch: Double?
    #endif

    static let mapReadyWait = 0.6

    init(film: CityDayFilm, images: [Int: UIImage], reduceMotion: Bool, onFrame: (@MainActor (Double) -> Void)? = nil) {
        baseFilm = film
        self.images = images
        calmActive = film.calm || reduceMotion
        self.onFrame = onFrame
        let shown = film.shown
        var report = FilmMeasurement(stops: film.points.count, calm: film.calm || reduceMotion, length: film.length)
        report.photosAsked = shown.count
        report.photosSharp = shown.filter { images[$0] != nil }.count
        report.photosMissing = shown.filter { images[$0] == nil }.count
        report.lowPowerAtStart = ProcessInfo.processInfo.isLowPowerModeEnabled
        report.warmthAtStart = Self.warmth()
        measurement = report
    }

    func activeFilm(reduceMotion: Bool) -> CityDayFilm {
        let calm = baseFilm.calm || reduceMotion
        if calm != calmActive {
            calmActive = calm
            measurement.calm = calm
        }
        return baseFilm.withCalm(calm)
    }

    func start() {
        guard link == nil, !isFinished else { return }
        prepareSoftBackdrops()
        // Emit `0` immediately on mount so screen recordings never keep the previous test's final clock during warm-up.
        onFrame?(time)
        let link = CADisplayLink(target: CityDayTick(player: self), selector: #selector(CityDayTick.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func pause() {
        guard isRunning, !isFinished else { return }
        isRunning = false
        lastNow = nil
        measurement.paused()
        link?.isPaused = true
    }

    func resume() {
        guard !isRunning, !isFinished else { return }
        isRunning = true
        lastNow = nil
        link?.isPaused = false
    }

    func stop() {
        link?.invalidate()
        link = nil
        softTask?.cancel()
        softTask = nil
        soft.removeAll()
        record()
    }

    func noteMapLoading(_ loading: Bool, failed: Bool = false) {
        mapLoading = loading
        if failed { loadFailures += 1 }
    }

    func noteMapRendered(fully: Bool) {
        mapDrawn = fully
    }

    fileprivate func tick(_ link: CADisplayLink) {
        guard isRunning, !isFinished else {
            lastNow = nil
            return
        }
        let screen = link.targetTimestamp
        #if DEBUG
        let now = proofTime(screen)
        #else
        let now = screen
        #endif
        let gap = lastNow.map { max(now - $0, 0) }
        lastNow = now
        if !isWarm {
            warmUp += gap ?? 0
            smoothFrames = gap.map { $0 <= FilmMeasurement.hitch } == true ? smoothFrames + 1 : 0
            let mapReady = mapDrawn || baseFilm.region == nil || warmUp >= Self.mapReadyWait
            if (smoothFrames >= FilmTimeline.warmFrames && mapReady) || warmUp >= FilmTimeline.longestWarmUp {
                isWarm = true
                #if DEBUG
                log?(String(format: "FILM_WARM warmUp=%.2f title=0.00", warmUp))
                #endif
            }
            onFrame?(time)
            return
        }
        let film = baseFilm.withCalm(calmActive)
        let step = min(gap ?? 0, FilmTimeline.longestStep)
        time = min(time + step, film.length)
        let frame = film.frame(at: time)
        measurement.frame(at: screen, part: film.part(at: time), period: link.targetTimestamp - link.timestamp)
        measurement.map(at: screen, seen: frame.map > 0.01 && frame.page < 0.99, loading: mapLoading, drawing: !mapDrawn)
        onFrame?(time)
        if time >= film.length { finish() }
    }

    private func finish() {
        isFinished = true
        link?.invalidate()
        link = nil
        measurement.finished = true
        record()
    }

    private func record() {
        guard !recorded else { return }
        recorded = true
        measurement.warmUp = Int((warmUp * 1_000).rounded())
        measurement.loadFailures = loadFailures
        measurement.lowPowerAtEnd = ProcessInfo.processInfo.isLowPowerModeEnabled
        measurement.warmthAtEnd = Self.warmth()
        WorldMapDiagnostics.store(film: measurement)
        #if DEBUG
        for line in measurement.lines { log?("FILM_REPORT \(line)") }
        #endif
    }

    private func prepareSoftBackdrops() {
        guard softTask == nil else { return }
        let indices = baseFilm.shown
        let given = images
        softTask = Task { [weak self] in
            for index in indices {
                guard !Task.isCancelled else { return }
                guard let image = given[index] else { continue }
                let blurred = await Self.makeSoft(image)
                guard !Task.isCancelled, let self, let blurred else { continue }
                self.soft[index] = blurred
            }
        }
    }

    nonisolated private static func makeSoft(_ image: UIImage) async -> UIImage? {
        FilmPictureCut.soft(image)
    }

    #if DEBUG
    private func proofTime(_ screen: Double) -> Double {
        guard FilmPlayer.proofSpeed != 1 else { return screen }
        let epoch = proofEpoch ?? screen
        proofEpoch = epoch
        return epoch + (screen - epoch) * FilmPlayer.proofSpeed
    }
    #endif

    private static func warmth() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }
}

@MainActor private final class CityDayTick: NSObject {
    weak var player: CityDayPlayer?

    init(player: CityDayPlayer) {
        self.player = player
        super.init()
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let player else {
            link.invalidate()
            return
        }
        player.tick(link)
    }
}

/// The town's map: drawn, muted, light, without Apple's points of interest; a warm dot where photos of the day were taken.
struct CityDayMap: UIViewRepresentable {
    let points: [GeoCoordinate]
    let start: CityDayFilm.Region
    let end: CityDayFilm.Region
    let settled: Double
    let player: CityDayPlayer?

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        let drawn = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        drawn.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = drawn
        map.overrideUserInterfaceStyle = .light
        map.isUserInteractionEnabled = false
        map.showsCompass = false
        map.showsScale = false
        map.accessibilityElementsHidden = true
        map.register(CityDayDot.self, forAnnotationViewWithReuseIdentifier: CityDayDot.identifier)
        context.coordinator.player = player
        map.delegate = context.coordinator
        map.addAnnotations(points.map { point in
            let dot = MKPointAnnotation()
            dot.coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
            return dot
        })
        map.setRegion(region(settled), animated: false)
        context.coordinator.shown = settled
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.player = player
        guard context.coordinator.shown != settled else { return }
        context.coordinator.shown = settled
        map.setRegion(region(settled), animated: false)
    }

    func makeCoordinator() -> CityDayMapCoordinator { CityDayMapCoordinator() }

    private func region(_ share: Double) -> MKCoordinateRegion {
        let latitude = start.latitudeSpan * pow(end.latitudeSpan / start.latitudeSpan, share)
        let longitude = start.longitudeSpan * pow(end.longitudeSpan / start.longitudeSpan, share)
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: end.center.latitude, longitude: end.center.longitude),
                                  span: MKCoordinateSpan(latitudeDelta: latitude, longitudeDelta: longitude))
    }
}

@MainActor final class CityDayMapCoordinator: NSObject {
    var shown = -1.0
    weak var player: CityDayPlayer?
}

extension CityDayMapCoordinator: @preconcurrency MKMapViewDelegate {
    func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
        mapView.dequeueReusableAnnotationView(withIdentifier: CityDayDot.identifier, for: annotation)
    }

    func mapViewWillStartLoadingMap(_ mapView: MKMapView) { player?.noteMapLoading(true) }
    func mapViewDidFinishLoadingMap(_ mapView: MKMapView) { player?.noteMapLoading(false) }
    func mapViewDidFailLoadingMap(_ mapView: MKMapView, withError error: any Error) { player?.noteMapLoading(false, failed: true) }
    func mapViewWillStartRenderingMap(_ mapView: MKMapView) { player?.noteMapRendered(fully: false) }
    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) { player?.noteMapRendered(fully: fullyRendered) }
}

final class CityDayDot: MKAnnotationView {
    static let identifier = "cityday.dot"
    static let side: CGFloat = 14

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        backgroundColor = FilmStyle.hotLine
        layer.cornerRadius = Self.side / 2
        layer.borderColor = UIColor.white.cgColor
        layer.borderWidth = 2.5
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1)
        isAccessibilityElement = false
        canShowCallout = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

/// Localized city-day captions (`H6`), preserving exact German formatting (`8:40 bis 21:18 Uhr`) when running in German.
@MainActor enum CityDayTexts {
    static func word(_ part: CityDayFilm.Daypart) -> String {
        switch part {
        case .morning: String(localized: "morgens")
        case .midday: String(localized: "mittags")
        case .evening: String(localized: "abends")
        }
    }

    static func date(_ film: CityDayFilm, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMMyyyy")
        if let clock = film.firstClock {
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            return formatter.string(from: clock)
        }
        return formatter.string(from: film.day)
    }

    static func numbers(_ film: CityDayFilm, locale: Locale = .current) -> String {
        let photos = FilmTexts.photos(film.count)
        guard let first = film.firstClock, let last = film.lastClock else { return photos }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        let preferred = Bundle.main.preferredLocalizations.first ?? locale.language.languageCode?.identifier ?? "de"
        if preferred.hasPrefix("de") {
            formatter.dateFormat = "H:mm"
            return String(localized: "\(photos) · \(formatter.string(from: first)) bis \(formatter.string(from: last)) Uhr")
        }
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return "\(photos) · \(formatter.string(from: first)) – \(formatter.string(from: last))"
    }
}
