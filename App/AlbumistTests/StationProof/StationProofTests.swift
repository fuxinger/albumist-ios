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
// The flight follows the concept (KONZEPTE.md, „Durch deine Augen“): no zoom from space, already in
// motion high over the approach, down from behind the standpoint, slowing, turning to the photo's
// heading and lifting the gaze to the horizon, then the landscape dissolves into the photo while the
// motion goes on forward (the photo pushes in, never back). Place and time only on the photo.
// Photo: „Seceda 2.518 (Unsplash)“, Wikimedia Commons, CC0
// (https://commons.wikimedia.org/wiki/File:Seceda_2.518_(Unsplash).jpg), sha256 c6f056d1384a5f99….
// Standpoint, time and heading are set for the sample trip of the drafts, not read from the photo.
// A proof only, on a proof branch: never merged.

private enum ProofStation {
    static let name = "Seceda"
    static let detail = "2.518 m · 13. Juli, 07:58"
    static let standpoint = CLLocationCoordinate2D(latitude: 46.6008, longitude: 11.7235)
    /// About 1.2 km ahead of the standpoint along the heading: a camera 1,200 m from it at a pitch
    /// of 78° stands about 250 m above where the photo was taken (eye level is not possible in MapKit).
    static let lookAt = CLLocationCoordinate2D(latitude: 46.6044, longitude: 11.7379)
    static let heading = 70.0
    /// The approach from behind the standpoint (bearing 250°): 9 km and 2.5 km back.
    static let farBehind = CLLocationCoordinate2D(latitude: 46.5731, longitude: 11.6129)
    static let nearBehind = CLLocationCoordinate2D(latitude: 46.5931, longitude: 11.6928)
    /// The way up from the valley (set for the sample trip).
    static let route = [
        CLLocationCoordinate2D(latitude: 46.5767, longitude: 11.6716),
        CLLocationCoordinate2D(latitude: 46.5862, longitude: 11.6950),
        CLLocationCoordinate2D(latitude: 46.5955, longitude: 11.7140),
        standpoint
    ]
    /// A warm tone for line and dot, a warm white for type (the build takes them from the photos).
    static let warm = Color(red: 1.0, green: 0.80, blue: 0.52)
    static let warmWhite = Color(red: 1.0, green: 0.95, blue: 0.88)
    /// Under the map while it loads, before the flight (in the film: the previous photo).
    static let cover = Color(white: 0.07)

    /// Where the flight starts, already high over the approach, and where it ends.
    static var startCamera: MapCamera {
        MapCamera(centerCoordinate: farBehind, distance: 20_000, heading: 58, pitch: 48)
    }

    static var endCamera: MapCamera {
        MapCamera(centerCoordinate: lookAt, distance: 1_200, heading: heading, pitch: 78)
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
    /// 3D map twice, then the still pictures.
    static var all: [ProofRun] {
        [
            ProofRun(name: "apple-warmup", kind: .flight(.imagery(elevation: .realistic)), seconds: 15.5),
            ProofRun(name: "apple", kind: .flight(.imagery(elevation: .realistic)), seconds: 15.5),
            ProofRun(name: "own", kind: .globe, seconds: 15.5),
            ProofRun(name: "standard-warmup", kind: .flight(.standard(elevation: .realistic)), seconds: 15.5),
            ProofRun(name: "apple-standard", kind: .flight(.standard(elevation: .realistic)), seconds: 15.5),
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
    @State private var coverOpacity = 1.0
    @State private var showsDot = false
    @State private var dives = false
    @State private var pushesIn = false
    @State private var showsTitle = false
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
                ProofStation.cover
                if let snapshot {
                    Image(uiImage: snapshot)
                        .resizable()
                        .scaledToFill()
                }
            }
            if run.showsStation {
                dot
                photoLayer
                titleLayer
                ProofStation.cover
                    .opacity(coverOpacity)
            }
        }
        .ignoresSafeArea()
        .background(Color.black)
        .task { await play() }
    }

    /// 7.5 s: high over the approach, down from behind, slower and slower (each step of distance
    /// shrinks less and lasts longer), turning to the photo's heading, the gaze lifting to the horizon.
    private func appleMap(_ style: MapStyle) -> some View {
        Map(initialPosition: .camera(ProofStation.startCamera)) {
            MapPolyline(coordinates: ProofStation.route)
                .stroke(ProofStation.warm, lineWidth: 4)
        }
        .mapStyle(style)
        .mapCameraKeyframeAnimator(trigger: flight) { _ in
            KeyframeTrack(\MapCamera.centerCoordinate) {
                CubicKeyframe(ProofStation.nearBehind, duration: 3.6)
                CubicKeyframe(ProofStation.lookAt, duration: 3.9)
            }
            KeyframeTrack(\MapCamera.distance) {
                CubicKeyframe(11_000, duration: 1.4)
                CubicKeyframe(5_800, duration: 1.5)
                CubicKeyframe(3_000, duration: 1.5)
                CubicKeyframe(1_700, duration: 1.5)
                CubicKeyframe(1_200, duration: 1.6)
            }
            KeyframeTrack(\MapCamera.pitch) {
                CubicKeyframe(56, duration: 2.5)
                CubicKeyframe(66, duration: 2.5)
                CubicKeyframe(78, duration: 2.5)
            }
            KeyframeTrack(\MapCamera.heading) {
                CubicKeyframe(66, duration: 3.5)
                CubicKeyframe(ProofStation.heading, duration: 4.0)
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
            .frame(width: 12, height: 12)
            .shadow(color: ProofStation.warm.opacity(0.9), radius: 14)
            .opacity(showsDot && !dives ? 1 : 0)
    }

    /// The photo only ever moves forward: it starts at its own size and pushes in slowly from the
    /// moment it appears, carrying on the camera's motion. A: the landscape dissolves into it.
    /// B: it opens from the warm dot with a soft edge.
    @ViewBuilder private var photoLayer: some View {
        let picture = Image(uiImage: photo)
            .resizable()
            .scaledToFill()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .scaleEffect(pushesIn ? 1.08 : 1.0)
            .clipped()
        if isGlobe {
            picture.mask { Circle().scale(dives ? 2.6 : 0.02).blur(radius: 28) }
        } else {
            picture.opacity(dives ? 1 : 0)
        }
    }

    /// Place and time on the photo only (never over Apple's map, its logo or its legal link).
    private var titleLayer: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [.clear, .black.opacity(0.42)], startPoint: UnitPoint(x: 0.5, y: 0.55), endPoint: .bottom)
            VStack(alignment: .leading, spacing: 4) {
                Text(ProofStation.name)
                    .font(.system(size: 34, weight: .semibold))
                Text(ProofStation.detail)
                    .font(.system(size: 17))
            }
            .foregroundStyle(ProofStation.warmWhite)
            .shadow(color: .black.opacity(0.35), radius: 8, y: 1)
            .padding(.leading, 24)
            .padding(.bottom, 72)
        }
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
            // 2 s for the tiles under the cover, then the flight is already moving as the cover lifts.
            try? await Task.sleep(for: .seconds(2))
            StationProofTests.mark("flight", run.name)
            flight += 1
            withAnimation(.easeOut(duration: 0.9)) { coverOpacity = 0 }
            try? await Task.sleep(for: .seconds(6.6))
        case .globe:
            try? await Task.sleep(for: .seconds(2))
            StationProofTests.mark("flight", run.name)
            controller.fly(to: GlobeCamera(center: GeoCoordinate(latitude: 46.6008, longitude: 11.7235),
                                           widthMeters: 3_200_000), duration: 7.2)
            withAnimation(.easeOut(duration: 0.9)) { coverOpacity = 0 }
            try? await Task.sleep(for: .seconds(5.6))
            withAnimation(.easeOut(duration: 0.6)) { showsDot = true }
            try? await Task.sleep(for: .seconds(1.0))
        }
        // Into the photo while the camera still moves (A: 0.9 s before the flight ends, B: 0.6 s).
        StationProofTests.mark("dive", run.name)
        withAnimation(.easeInOut(duration: 1.6)) { dives = true }
        withAnimation(.easeOut(duration: 6.0)) { pushesIn = true }
        try? await Task.sleep(for: .seconds(1.7))
        withAnimation(.easeOut(duration: 0.8)) { showsTitle = true }
    }

    private static func makeSnapshot(_ run: ProofRun) async -> UIImage? {
        let options = MKMapSnapshotter.Options()
        options.camera = MKMapCamera(lookingAtCenter: ProofStation.lookAt, fromDistance: 1_200, pitch: 78,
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
            let europe = GlobeCamera(center: GeoCoordinate(latitude: 44.2, longitude: 3.5), widthMeters: 7_000_000)
            let view = StationProofView(run: run, photo: photo, controller: GlobeController(camera: europe),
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
