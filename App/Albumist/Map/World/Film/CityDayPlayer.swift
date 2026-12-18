import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// Frame clock, warm-up gate, background/manual pause state, soft-backdrop + 2.5D depth precomputation, and privacy-safe
/// diagnostic measurement (`FilmMeasurement`) for `CityDayFilmView` (`A6`, `H6`, `Sprint C`).
@MainActor @Observable
final class CityDayPlayer {
    private(set) var time = 0.0
    private(set) var isRunning = true
    private(set) var isFinished = false
    private(set) var isWarm = false
    private(set) var soft: [Int: UIImage] = [:]
    /// Precomputed 2.5D depth maps (`96 × 160` `R8`, ~15 KB each) for `CityDayFilm.shown` when `!calmActive`.
    private(set) var depth: [Int: FilmDepthMap] = [:]

    @ObservationIgnored let baseFilm: CityDayFilm
    @ObservationIgnored let images: [Int: UIImage]
    @ObservationIgnored private(set) var measurement: FilmMeasurement
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var prepTask: Task<Void, Never>?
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
        prepareBackdropsAndDepth()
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
        prepTask?.cancel()
        prepTask = nil
        soft.removeAll()
        depth.removeAll()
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
            if (smoothFrames >= FilmTimeline.warmFrames && mapReady)
                || (warmUp >= Self.mapReadyWait && smoothFrames >= 2)
                || warmUp >= FilmTimeline.longestWarmUp {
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
        #if DEBUG
        if measurement.frames % 15 == 1 {
            log?(String(format: "FILM_CITYDAY_FRAME t=%.2f mapDrawn=%d loading=%d", time, mapDrawn ? 1 : 0, mapLoading ? 1 : 0))
        }
        #endif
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

    private func prepareBackdropsAndDepth() {
        guard prepTask == nil else { return }
        let indices = baseFilm.shown
        let given = images
        let wantsDepth = !calmActive
        prepTask = Task { [weak self] in
            for index in indices {
                guard !Task.isCancelled else { return }
                guard let image = given[index] else { continue }
                let blurred = await Self.makeSoft(image)
                guard !Task.isCancelled, let self else { return }
                if let blurred { self.soft[index] = blurred }
            }
            guard wantsDepth else { return }
            for index in indices {
                guard !Task.isCancelled else { return }
                guard let image = given[index] else { continue }
                let map = await Self.makeDepth(image)
                guard !Task.isCancelled, let self, let map else { continue }
                self.depth[index] = map
            }
        }
    }

    nonisolated private static func makeSoft(_ image: UIImage) async -> UIImage? {
        FilmPictureCut.soft(image)
    }

    nonisolated private static func makeDepth(_ image: UIImage) async -> FilmDepthMap? {
        let longest: CGFloat = 384
        let scale = min(longest / max(image.size.width, image.size.height, 1), 1)
        let small = CGSize(width: max(1, (image.size.width * scale).rounded()),
                           height: max(1, (image.size.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let upright = UIGraphicsImageRenderer(size: small, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: small))
        }
        guard let cg = upright.cgImage else { return nil }
        let scene = FilmDepthExtractor.analyzeScene(cg)
        let extracted = await FilmDepthExtractor.extract(uprightCG: cg, assetID: nil, scene: scene)
        return extracted.withPrebuiltTextures(for: image)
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

final class CityDaySpotAnnotation: NSObject, MKAnnotation {
    let index: Int
    let coordinate: CLLocationCoordinate2D

    init(index: Int, coordinate: GeoCoordinate) {
        self.index = index
        self.coordinate = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}

/// Muted town map illuminating each photo spot in chronological daylight order (`pointGlows`), with zero route lines.
struct CityDayMap: UIViewRepresentable {
    let points: [GeoCoordinate]
    var pointGlows: [Double] = []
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
        context.coordinator.glows = pointGlows
        map.delegate = context.coordinator
        let spots = points.enumerated().map { CityDaySpotAnnotation(index: $0.offset, coordinate: $0.element) }
        context.coordinator.spots = spots
        map.addAnnotations(spots)
        map.setRegion(region(settled), animated: false)
        context.coordinator.shown = settled
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.player = player
        if context.coordinator.glows != pointGlows {
            context.coordinator.glows = pointGlows
            context.coordinator.applyGlows(in: map)
        }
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
    var spots: [CityDaySpotAnnotation] = []
    var glows: [Double] = []
    weak var player: CityDayPlayer?

    func applyGlows(in map: MKMapView) {
        for spot in spots {
            let glow = glows.indices.contains(spot.index) ? glows[spot.index] : 1.0
            (map.view(for: spot) as? CityDayDot)?.setGlow(glow)
        }
    }
}

extension CityDayMapCoordinator: @preconcurrency MKMapViewDelegate {
    func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
        let view = mapView.dequeueReusableAnnotationView(withIdentifier: CityDayDot.identifier, for: annotation)
        if let spot = annotation as? CityDaySpotAnnotation, let dot = view as? CityDayDot {
            let glow = glows.indices.contains(spot.index) ? glows[spot.index] : 1.0
            dot.setGlow(glow)
        }
        return view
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
    static let haloSide: CGFloat = 28

    private let halo = UIView()
    private let core = UIView()
    private(set) var currentGlow = 1.0

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: Self.haloSide, height: Self.haloSide)
        backgroundColor = .clear
        halo.frame = bounds
        halo.backgroundColor = FilmStyle.warmLine.withAlphaComponent(0.34)
        halo.layer.cornerRadius = Self.haloSide / 2
        addSubview(halo)

        let inset = (Self.haloSide - Self.side) / 2
        core.frame = CGRect(x: inset, y: inset, width: Self.side, height: Self.side)
        core.backgroundColor = FilmStyle.hotLine
        core.layer.cornerRadius = Self.side / 2
        core.layer.borderColor = UIColor.white.cgColor
        core.layer.borderWidth = 2.5
        core.layer.shadowColor = UIColor.black.cgColor
        core.layer.shadowOpacity = 0.3
        core.layer.shadowRadius = 3
        core.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(core)

        isAccessibilityElement = false
        canShowCallout = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func setGlow(_ glow: Double) {
        let clamped = min(max(glow, 0), 1)
        currentGlow = clamped
        alpha = CGFloat(0.22 + 0.78 * clamped)
        let scale = CGFloat(0.65 + 0.35 * clamped)
        halo.alpha = CGFloat(clamped)
        halo.transform = CGAffineTransform(scaleX: scale, y: scale)
    }
}
