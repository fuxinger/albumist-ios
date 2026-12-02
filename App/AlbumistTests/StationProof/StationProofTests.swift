import MapKit
import SwiftUI
import UIKit
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

// Mac proof of the Karte strand (2.12.2026, Fuchs: „Du kannst jetzt schon bauen“): one station of
// the chosen concept „Durch deine Augen“ in two versions, recorded by this branch's proof workflow.
//   A, in the app: Apple's 3D map (MapKit, realistic elevation) flies to where the photo was taken,
//      looking where it looked, then into the photo.
//   B, for sharing: no Apple map imagery (DPLA Attachment 6, 2.3 and 2.5), our own globe with NASA's
//      Blue Marble, warmed (our own image may be recoloured, Apple's map never), then into the photo.
// Second recording: in the first one Apple's satellite map stayed grey on this Mac's simulator, so
// a flight on Apple's standard 3D map and three still pictures follow, to see which styles it draws.
// Each part starts after a black slate with a ticking counter; the workflow's recording is cut there.
// Photo: „Seceda 2.518 (Unsplash)“, Wikimedia Commons, CC0
// (https://commons.wikimedia.org/wiki/File:Seceda_2.518_(Unsplash).jpg), sha256 c6f056d1384a5f99….
// Standpoint, time and heading are set for the sample trip of the drafts, not read from the photo.
// A proof only, on a proof branch: never merged.

private enum ProofStation {
    static let name = "Seceda"
    static let detail = "13. Juli · 07:58 · 2.518 m"
    static let standpoint = CLLocationCoordinate2D(latitude: 46.6008, longitude: 11.7235)
    /// About 1.1 km ahead of the standpoint along the heading: a camera 1,200 m from it at a pitch
    /// of 72° stands roughly where the photo was taken.
    static let lookAt = CLLocationCoordinate2D(latitude: 46.6043, longitude: 11.7375)
    static let heading = 70.0
    /// The way up from the valley (set for the sample trip).
    static let route = [
        CLLocationCoordinate2D(latitude: 46.5767, longitude: 11.6716),
        CLLocationCoordinate2D(latitude: 46.5862, longitude: 11.6950),
        CLLocationCoordinate2D(latitude: 46.5955, longitude: 11.7140),
        standpoint
    ]
    /// A warm tone for line and type (the build takes it from the photos).
    static let warm = Color(red: 1.0, green: 0.80, blue: 0.52)

    /// Where the flight ends: at the standpoint, looking along the heading.
    static var endCamera: MapCamera {
        MapCamera(centerCoordinate: lookAt, distance: 1_200, heading: heading, pitch: 72)
    }
}

/// One part of the recording.
private struct ProofRun {
    enum Kind {
        /// Apple's map flies from far out to the standpoint, then into the photo.
        case flight(MapStyle)
        /// Our own globe (no Apple map imagery), then into the photo.
        case globe
        /// Apple's map standing still: which styles this Mac's simulator draws at all.
        case still(MapStyle, MapCamera)
        /// A picture of Apple's satellite map in 3D made by MKMapSnapshotter.
        case snapshot
    }

    let name: String
    let kind: Kind
    let seconds: Double

    var showsStation: Bool {
        switch kind {
        case .flight, .globe: return true
        case .still, .snapshot: return false
        }
    }

    /// Apple's satellite map twice (the first flight loads the tiles), our own globe, Apple's standard
    /// 3D map, then the still pictures.
    static var all: [ProofRun] {
        [
            ProofRun(name: "apple-warmup", kind: .flight(.imagery(elevation: .realistic)), seconds: 17),
            ProofRun(name: "apple", kind: .flight(.imagery(elevation: .realistic)), seconds: 17),
            ProofRun(name: "own", kind: .globe, seconds: 16),
            ProofRun(name: "apple-standard", kind: .flight(.standard(elevation: .realistic)), seconds: 17),
            ProofRun(name: "still-imagery-flat", kind: .still(.imagery(elevation: .flat),
                     MapCamera(centerCoordinate: ProofStation.standpoint, distance: 12_000, heading: 0, pitch: 0)), seconds: 7),
            ProofRun(name: "still-hybrid-realistic", kind: .still(.hybrid(elevation: .realistic), ProofStation.endCamera),
                     seconds: 7),
            ProofRun(name: "snapshot-imagery-realistic", kind: .snapshot, seconds: 9)
        ]
    }
}

/// Full screen without the status bar and the home indicator, like the film in the app.
private final class ProofHost: UIHostingController<AnyView> {
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
}

/// Black with a small ticking counter: the workflow finds the cuts here (more than 95 % black), and
/// the counter keeps the simulator drawing, so the recording cannot skip the pause.
private struct ProofSlate: View {
    let label: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            Text("\(label)  \(String(format: "%.1f", context.date.timeIntervalSince1970.truncatingRemainder(dividingBy: 100)))")
                .font(.system(size: 15, weight: .medium).monospacedDigit())
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .ignoresSafeArea()
    }
}

private struct StationProofView: View {
    let run: ProofRun
    let photo: UIImage
    let controller: GlobeController
    let metrics: PrototypeMetrics

    @State private var flight = 0
    @State private var showsTitle = false
    @State private var showsDot = false
    @State private var dives = false
    @State private var pushesIn = false
    @State private var snapshot: UIImage?

    private var isGlobe: Bool {
        if case .globe = run.kind { return true }
        return false
    }

    var body: some View {
        ZStack {
            switch run.kind {
            case .flight(let style):
                appleMap(style)
            case .globe:
                ownGlobe
            case .still(let style, let camera):
                Map(initialPosition: .camera(camera))
                    .mapStyle(style)
            case .snapshot:
                if let snapshot {
                    Image(uiImage: snapshot)
                        .resizable()
                        .scaledToFill()
                }
            }
            if run.showsStation {
                dot
                photoLayer
                title
            }
        }
        .ignoresSafeArea()
        .background(Color.black)
        .task { await play() }
    }

    private func appleMap(_ style: MapStyle) -> some View {
        Map(initialPosition: .camera(MapCamera(centerCoordinate: ProofStation.standpoint, distance: 2_400_000,
                                               heading: 0, pitch: 0))) {
            MapPolyline(coordinates: ProofStation.route)
                .stroke(ProofStation.warm, lineWidth: 5)
        }
        .mapStyle(style)
        .mapCameraKeyframeAnimator(trigger: flight) { _ in
            KeyframeTrack(\MapCamera.centerCoordinate) {
                CubicKeyframe(ProofStation.standpoint, duration: 5.5)
                CubicKeyframe(ProofStation.lookAt, duration: 3.0)
            }
            // Equal steps of zoom: every 1.4 s about a quarter of the distance.
            KeyframeTrack(\MapCamera.distance) {
                CubicKeyframe(700_000, duration: 1.4)
                CubicKeyframe(180_000, duration: 1.4)
                CubicKeyframe(45_000, duration: 1.4)
                CubicKeyframe(12_000, duration: 1.4)
                CubicKeyframe(3_500, duration: 1.5)
                CubicKeyframe(1_200, duration: 1.4)
            }
            KeyframeTrack(\MapCamera.pitch) {
                CubicKeyframe(0, duration: 3.5)
                CubicKeyframe(35, duration: 2.5)
                CubicKeyframe(72, duration: 2.5)
            }
            KeyframeTrack(\MapCamera.heading) {
                CubicKeyframe(0, duration: 3.5)
                CubicKeyframe(ProofStation.heading, duration: 5.0)
            }
        }
    }

    private var ownGlobe: some View {
        OwnGlobeView(scene: GlobeScene(arcs: [], pins: [], countries: [], trips: [], home: nil, focus: nil),
                     outlines: [], controller: controller, metrics: metrics, onHandover: { _ in })
            .colorMultiply(Color(red: 1.0, green: 0.93, blue: 0.82))
    }

    private var dot: some View {
        Circle()
            .fill(ProofStation.warm)
            .frame(width: 14, height: 14)
            .shadow(color: ProofStation.warm.opacity(0.9), radius: 12)
            .opacity(showsDot && !dives ? 1 : 0)
    }

    @ViewBuilder private var photoLayer: some View {
        let picture = Image(uiImage: photo)
            .resizable()
            .scaledToFill()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .scaleEffect(pushesIn ? 1.06 : (dives ? 1.0 : (isGlobe ? 1.3 : 1.08)))
            .clipped()
        if isGlobe {
            picture.mask { Circle().scale(dives ? 2.4 : 0.001) }
        } else {
            picture.opacity(dives ? 1 : 0)
        }
    }

    private var title: some View {
        VStack(spacing: 6) {
            Text(ProofStation.name)
                .font(.system(size: 44, weight: .bold))
            Text(ProofStation.detail)
                .font(.headline)
        }
        .foregroundStyle(ProofStation.warm)
        .shadow(color: .black.opacity(0.5), radius: 10, y: 2)
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.top, 96)
        .opacity(showsTitle ? 1 : 0)
    }

    private func play() async {
        switch run.kind {
        case .still:
            return
        case .snapshot:
            snapshot = await Self.makeSnapshot(run)
            return
        case .flight:
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.easeOut(duration: 0.8)) { showsTitle = true }
            StationProofTests.mark("flight", run.name)
            flight += 1
            try? await Task.sleep(for: .seconds(8.7))
            StationProofTests.mark("dive", run.name)
            withAnimation(.easeInOut(duration: 1.4)) { dives = true }
        case .globe:
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.easeOut(duration: 0.8)) { showsTitle = true }
            StationProofTests.mark("flight", run.name)
            controller.fly(to: GlobeCamera(center: GeoCoordinate(latitude: 46.6008, longitude: 11.7235),
                                           widthMeters: 3_200_000), duration: 6.5)
            try? await Task.sleep(for: .seconds(6.6))
            withAnimation(.easeOut(duration: 0.6)) { showsDot = true }
            try? await Task.sleep(for: .seconds(0.9))
            StationProofTests.mark("dive", run.name)
            withAnimation(.easeInOut(duration: 1.6)) { dives = true }
        }
        try? await Task.sleep(for: .seconds(1.6))
        withAnimation(.linear(duration: 4)) { pushesIn = true }
    }

    private static func makeSnapshot(_ run: ProofRun) async -> UIImage? {
        let options = MKMapSnapshotter.Options()
        options.camera = MKMapCamera(lookingAtCenter: ProofStation.lookAt, fromDistance: 1_200, pitch: 72,
                                     heading: ProofStation.heading)
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        options.size = CGSize(width: 393, height: 852)
        let started = Date()
        let image: UIImage? = await withCheckedContinuation { continuation in
            MKMapSnapshotter(options: options).start(with: .main) { result, error in
                if let error { print("STATION_PROOF snapshot error=\(error.localizedDescription)") }
                continuation.resume(returning: result?.image)
            }
        }
        let seconds = String(format: "%.1f", Date().timeIntervalSince(started))
        StationProofTests.mark("snapshot \(image == nil ? "none" : "made") seconds=\(seconds)", run.name)
        return image
    }
}

@MainActor
final class StationProofTests: XCTestCase {
    /// Every part after a black slate; the workflow records the simulator's screen and cuts at the slates.
    func testOneStationInBothVersions() async throws {
        let photo = try XCTUnwrap(Self.photo(), "The photo next to this file could not be read")
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = ProofHost(rootView: AnyView(ProofSlate(label: "start")))
        window.makeKeyAndVisible()
        for (index, run) in ProofRun.all.enumerated() {
            window.rootViewController = ProofHost(rootView: AnyView(ProofSlate(label: "\(index) \(run.name)")))
            Self.mark("slate run=\(index)", run.name)
            try await Task.sleep(for: .seconds(1.5))
            let view = StationProofView(run: run, photo: photo, controller: GlobeController(camera: .wholeEarth),
                                        metrics: PrototypeMetrics())
            window.rootViewController = ProofHost(rootView: AnyView(view))
            Self.mark("start run=\(index)", run.name)
            try await Task.sleep(for: .seconds(run.seconds))
            Self.mark("end run=\(index)", run.name)
        }
        window.rootViewController = ProofHost(rootView: AnyView(ProofSlate(label: "end")))
        Self.mark("slate final", "end")
        try await Task.sleep(for: .seconds(1.5))
        window.isHidden = true
    }

    nonisolated static func mark(_ what: String, _ name: String) {
        let milliseconds = Int((Date().timeIntervalSince1970 * 1000).rounded())
        print("STATION_PROOF \(what) name=\(name) unix_ms=\(milliseconds)")
    }

    private static func photo() -> UIImage? {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        if let image = UIImage(contentsOfFile: here.appendingPathComponent("seceda-2518.jpg").path) { return image }
        let bundled = Bundle(for: StationProofTests.self).url(forResource: "seceda-2518", withExtension: "jpg")
        return bundled.flatMap { UIImage(contentsOfFile: $0.path) }
    }
}
