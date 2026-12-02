import MapKit
import SwiftUI
import UIKit
import XCTest
import AlbumistCore
import AlbumistMap
@testable import Albumist

// Mac proof of the Karte strand (2.12.2026, Fuchs: „Du kannst jetzt schon bauen“): one station of
// the chosen concept „Durch deine Augen“, recorded by this branch's proof workflow.
//   A, in the app: Apple's 3D map (MapKit, realistic elevation) flies to where the photo was taken,
//      looking where it looked, then into the photo.
//   B, for sharing: no Apple map imagery (DPLA Attachment 6, 2.3 and 2.5), our own globe. Recorded
//      again once its corrections are built (Fuchs 2.12. 02:13: the app version first).
// Third recording (Fuchs 2.12. 02:13 „Go“): the app version with the layout fix and the corrections of
// Fable's second review (fable-pruefung-2-aufnahme.md): the camera ends on the standpoint and moves in
// step with its distance (58–63 % of the distance per second, about 6 % at the switch), tilt and turn
// are done at 8.0 s, the switch into the photo takes 0.35 s after landing, the photo's motion only
// decays, its crop follows the subject, the line is thinner with faded ends, the calm version for
// Reduce Motion is new, and Apple's real camera is logged to measure the flight against the plan.
// Fourth recording: the third one's camera log showed that Apple's map caps the pitch by distance
// (35° above about 2,620 m, 60° above about 1,290 m, 70° below), so the planned 78° never came, the
// end looked down on rock without a horizon, and raising the cap made the picture jump. The flight
// is now the same plan a third of the size (from 6.7 km to 400 m, so the image moves the same), its
// pitch stays under each cap until the camera is close enough, and four still probes from 1,000 m to
// 200 m show how far Apple's map lets the camera look up there.
// Each part starts after a black slate with a ticking counter; the workflow's recording is cut there.
// Photo: „Seceda 2.518 (Unsplash)“, Wikimedia Commons, CC0
// (https://commons.wikimedia.org/wiki/File:Seceda_2.518_(Unsplash).jpg), sha256 c6f056d1384a5f99….
// Standpoint, time and heading are set for the sample trip of the drafts, not read from the photo.
// A proof only, on a proof branch: never merged.

private enum ProofStation {
    static let name = "Seceda"
    static let detail = "2.518 m · 13. Juli, 07:58"
    static let standpoint = CLLocationCoordinate2D(latitude: 46.6008, longitude: 11.7235)
    static let heading = 70.0
    /// Where the flight starts: 3 km behind the standpoint (bearing 250°), already high over the approach
    /// (Fable's plan started 9 km back at 20 km distance; this one is the same plan a third of the size).
    static let start = CLLocationCoordinate2D(latitude: 46.6008 + (46.5731 - 46.6008) / 3,
                                              longitude: 11.7235 + (11.6129 - 11.7235) / 3)
    /// The way up from the valley (set for the sample trip).
    static let route = [
        CLLocationCoordinate2D(latitude: 46.5767, longitude: 11.6716),
        CLLocationCoordinate2D(latitude: 46.5862, longitude: 11.6950),
        CLLocationCoordinate2D(latitude: 46.5955, longitude: 11.7140),
        standpoint
    ]
    /// A warm tone for the line, a warm white for type (the build takes them from the photos).
    static let warm = Color(red: 1.0, green: 0.80, blue: 0.52)
    static let warmWhite = Color(red: 1.0, green: 0.95, blue: 0.88)
    /// Under the map while it loads, before the flight (in the film: the previous photo).
    static let cover = Color(white: 0.07)
    /// The photo's subject, the Seceda peak, lies in pixel columns 925–1050 of 1,600 (Fable, round 2).
    static let subjectCenter: CGFloat = 987.5 / 1_600

    /// Where the flight starts: 35°, the most Apple's map allows above about 2,620 m.
    static var startCamera: MapCamera {
        MapCamera(centerCoordinate: start, distance: 6_667, heading: 44, pitch: 35)
    }

    /// On the standpoint (round 2, correction 1), 400 m away and looking up to 80° if Apple's map allows
    /// it that close: the eye 394 m behind the standpoint and 69 m above its ground, along the photo's heading.
    static var endCamera: MapCamera {
        MapCamera(centerCoordinate: standpoint, distance: 400, heading: heading, pitch: 80)
    }

    /// A still camera on the standpoint asking for 85°, to see how far Apple's map lets it look up there.
    static func probe(_ distance: Double) -> MapCamera {
        MapCamera(centerCoordinate: standpoint, distance: distance, heading: heading, pitch: 85)
    }

    /// A share of the way from the start to the standpoint (round 2, correction 2).
    static func along(_ share: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: start.latitude + share * (standpoint.latitude - start.latitude),
                               longitude: start.longitude + share * (standpoint.longitude - start.longitude))
    }

    /// Both ends faded, so the line never ends in a hook in front of the camera (round 2).
    static var routeStyle: LinearGradient {
        LinearGradient(gradient: Gradient(stops: [
            Gradient.Stop(color: warm.opacity(0), location: 0),
            Gradient.Stop(color: warm, location: 0.2),
            Gradient.Stop(color: warm, location: 0.7),
            Gradient.Stop(color: warm.opacity(0), location: 1)
        ]), startPoint: .leading, endPoint: .trailing)
    }

    /// The photo filling the screen, moved sideways so its subject sits in the middle (round 2,
    /// correction 6), never showing an edge of the photo. Only this frame is wider than the screen;
    /// the layer around it keeps the screen's size (the second recording's layout fault).
    static func photoFrame(_ photo: CGSize, in screen: CGSize) -> CGRect {
        guard photo.width > 0, photo.height > 0 else { return CGRect(origin: .zero, size: screen) }
        let fill = max(screen.width / photo.width, screen.height / photo.height)
        let width = photo.width * fill
        let height = photo.height * fill
        let x = min(0, max(screen.width - width, screen.width / 2 - subjectCenter * width))
        return CGRect(x: x, y: (screen.height - height) / 2, width: width, height: height)
    }
}

/// One part of the recording.
private struct ProofRun {
    enum Kind {
        /// Apple's map flies from high over the approach to the standpoint, then into the photo.
        case flight(MapStyle)
        /// The calm version for Reduce Motion: Apple's map stands still at the standpoint, then the
        /// photo dissolves in and stays still.
        case calm
        /// Our own globe (no Apple map imagery), then into the photo.
        case globe
        /// Apple's map standing still.
        case still(MapStyle, MapCamera)
        /// A picture of Apple's satellite map in 3D made by MKMapSnapshotter.
        case snapshot
    }

    let name: String
    let kind: Kind
    let seconds: Double

    var showsStation: Bool {
        switch kind {
        case .flight, .calm, .globe: return true
        case .still, .snapshot: return false
        }
    }

    /// Four still probes on the standpoint first (how far Apple's map lets the camera look up at 1,000,
    /// 600, 350 and 200 m; they also load the landing's tiles), Apple's satellite map flying twice (the
    /// first flight loads the tiles of the way), then the calm version.
    static var all: [ProofRun] {
        let satellite = MapStyle.imagery(elevation: .realistic)
        return [
            ProofRun(name: "probe-1000", kind: .still(satellite, ProofStation.probe(1_000)), seconds: 5),
            ProofRun(name: "probe-600", kind: .still(satellite, ProofStation.probe(600)), seconds: 5),
            ProofRun(name: "probe-350", kind: .still(satellite, ProofStation.probe(350)), seconds: 5),
            ProofRun(name: "probe-200", kind: .still(satellite, ProofStation.probe(200)), seconds: 5),
            ProofRun(name: "apple-warmup", kind: .flight(.imagery(elevation: .realistic)), seconds: 15.5),
            ProofRun(name: "apple", kind: .flight(.imagery(elevation: .realistic)), seconds: 15.5),
            ProofRun(name: "apple-calm", kind: .calm, seconds: 10.5)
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

/// Apple's real camera, ten times a second, to measure the flight against the plan (Fable, round 1).
private final class CameraLog {
    private var last = 0.0

    func note(_ camera: MapCamera, _ name: String, always: Bool = false) {
        let now = Date().timeIntervalSince1970
        guard always || now - last >= 0.1 else { return }
        last = now
        let values = String(format: "lat=%.5f lon=%.5f dist=%.0f pitch=%.1f heading=%.1f", camera.centerCoordinate.latitude,
                            camera.centerCoordinate.longitude, camera.distance, camera.pitch, camera.heading)
        StationProofTests.mark("camera \(values)", name)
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
    @State private var cameraLog = CameraLog()

    private var isGlobe: Bool {
        if case .globe = run.kind { return true }
        return false
    }

    var body: some View {
        ZStack {
            switch run.kind {
            case .flight(let style):
                appleMap(style)
            case .calm:
                Map(initialPosition: .camera(ProofStation.endCamera)) {
                    routeLine
                }
                .mapStyle(.imagery(elevation: .realistic))
                .onMapCameraChange(frequency: .onEnd) { context in
                    cameraLog.note(context.camera, run.name, always: true)
                }
            case .globe:
                ownGlobe
            case .still(let style, let camera):
                Map(initialPosition: .camera(camera))
                    .mapStyle(style)
                    .onMapCameraChange(frequency: .onEnd) { context in
                        cameraLog.note(context.camera, run.name, always: true)
                    }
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

    private var routeLine: some MapContent {
        MapPolyline(coordinates: ProofStation.route)
            .stroke(ProofStation.routeStyle, style: StrokeStyle(lineWidth: 2.75, lineCap: .round, lineJoin: .round))
    }

    /// 8.5 s along Fable's numbers (round 2, corrections 2–3) at a third of the size, keyframes at 0; 1;
    /// 2; 3; 4; 5; 5.5; 6; 6.5; 7; 7.5; 8; 8.5 s: the way in step with the distance (the picture grows
    /// evenly, then comes to rest), the distance shrinking 36 % a second and halving its pace in the
    /// landing, the turn from 44° to the photo's 70° done at 8.0 s. The gaze stays at 35° until the
    /// camera is under about 2,620 m, then lifts along one smooth curve to 80° at 8.0 s, always under
    /// Apple's cap at that distance (third recording: 60° above about 1,290 m, 70° below), so the cap
    /// never makes the picture jump; if Apple caps lower near the standpoint, the gaze stops there.
    private func appleMap(_ style: MapStyle) -> some View {
        Map(initialPosition: .camera(ProofStation.startCamera)) {
            routeLine
        }
        .mapStyle(style)
        .onMapCameraChange(frequency: .continuous) { context in
            cameraLog.note(context.camera, run.name)
        }
        .mapCameraKeyframeAnimator(trigger: flight) { _ in
            KeyframeTrack(\MapCamera.centerCoordinate) {
                CubicKeyframe(ProofStation.along(0.39), duration: 1)
                CubicKeyframe(ProofStation.along(0.64), duration: 1)
                CubicKeyframe(ProofStation.along(0.80), duration: 1)
                CubicKeyframe(ProofStation.along(0.90), duration: 1)
                CubicKeyframe(ProofStation.along(0.96), duration: 1)
                CubicKeyframe(ProofStation.along(0.98), duration: 0.5)
                CubicKeyframe(ProofStation.along(0.989), duration: 0.5)
                CubicKeyframe(ProofStation.along(0.994), duration: 0.5)
                CubicKeyframe(ProofStation.along(0.997), duration: 0.5)
                CubicKeyframe(ProofStation.along(0.998), duration: 0.5)
                CubicKeyframe(ProofStation.along(0.999), duration: 0.5)
                CubicKeyframe(ProofStation.standpoint, duration: 0.5)
            }
            KeyframeTrack(\MapCamera.distance) {
                CubicKeyframe(4_248, duration: 1)
                CubicKeyframe(2_706, duration: 1)
                CubicKeyframe(1_724, duration: 1)
                CubicKeyframe(1_099, duration: 1)
                CubicKeyframe(700, duration: 1)
                CubicKeyframe(585, duration: 0.5)
                CubicKeyframe(515, duration: 0.5)
                CubicKeyframe(471, duration: 0.5)
                CubicKeyframe(442, duration: 0.5)
                CubicKeyframe(422, duration: 0.5)
                CubicKeyframe(409, duration: 0.5)
                CubicKeyframe(400, duration: 0.5)
            }
            KeyframeTrack(\MapCamera.pitch) {
                CubicKeyframe(35.0, duration: 1)
                CubicKeyframe(35.0, duration: 1)
                CubicKeyframe(37.3, duration: 1)
                CubicKeyframe(45.3, duration: 1)
                CubicKeyframe(56.3, duration: 1)
                CubicKeyframe(62.1, duration: 0.5)
                CubicKeyframe(67.6, duration: 0.5)
                CubicKeyframe(72.5, duration: 0.5)
                CubicKeyframe(76.4, duration: 0.5)
                CubicKeyframe(79.1, duration: 0.5)
                CubicKeyframe(80.0, duration: 0.5)
                CubicKeyframe(80.0, duration: 0.5)
            }
            KeyframeTrack(\MapCamera.heading) {
                CubicKeyframe(44.0, duration: 1)
                CubicKeyframe(44.0, duration: 1)
                CubicKeyframe(44.3, duration: 1)
                CubicKeyframe(47.0, duration: 1)
                CubicKeyframe(53.2, duration: 1)
                CubicKeyframe(57.0, duration: 0.5)
                CubicKeyframe(60.8, duration: 0.5)
                CubicKeyframe(64.4, duration: 0.5)
                CubicKeyframe(67.3, duration: 0.5)
                CubicKeyframe(69.3, duration: 0.5)
                CubicKeyframe(70.0, duration: 0.5)
                CubicKeyframe(ProofStation.heading, duration: 0.5)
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

    /// The photo keeps the screen's size and is clipped there; inside, it fills the screen with its
    /// subject in the middle. It only ever moves forward. A: the landscape dissolves into it.
    /// B: it opens from the warm dot with a soft edge.
    @ViewBuilder private var photoLayer: some View {
        let picture = GeometryReader { proxy in
            let frame = ProofStation.photoFrame(photo.size, in: proxy.size)
            Image(uiImage: photo)
                .resizable()
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
        }
        .scaleEffect(pushesIn ? 1.04 : 1.0)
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
            // The tiles load under the cover: a fixed 2.5 s in this proof, because SwiftUI's Map does
            // not report when it has finished drawing (the build waits for MKMapView's report, round 2,
            // correction 5). The flight is already moving as the cover goes, in 0.35 s.
            try? await Task.sleep(for: .seconds(2.5))
            StationProofTests.mark("flight", run.name)
            flight += 1
            withAnimation(.easeOut(duration: 0.35)) { coverOpacity = 0 }
            try? await Task.sleep(for: .seconds(8.0))
            // Landed, the camera moving about 6 % of its distance a second: into the photo in 0.35 s.
            // The photo carries on at about the map's pace (5 % a second) and only slows down to 1.04
            // (round 2, correction 4), no start from standstill.
            StationProofTests.mark("dive", run.name)
            withAnimation(.easeInOut(duration: 0.35)) { dives = true }
            withAnimation(.timingCurve(0.12, 0.49, 0.35, 1.0, duration: 3.2)) { pushesIn = true }
            try? await Task.sleep(for: .seconds(1.2))
        case .calm:
            // Reduce Motion: no flight and no zoom. Apple's map stands still at the standpoint, then
            // the photo dissolves in slowly and stays still.
            try? await Task.sleep(for: .seconds(2.5))
            StationProofTests.mark("calm", run.name)
            withAnimation(.easeOut(duration: 0.35)) { coverOpacity = 0 }
            try? await Task.sleep(for: .seconds(2.5))
            StationProofTests.mark("dive", run.name)
            withAnimation(.easeInOut(duration: 0.8)) { dives = true }
            try? await Task.sleep(for: .seconds(1.6))
        case .globe:
            try? await Task.sleep(for: .seconds(2))
            StationProofTests.mark("flight", run.name)
            controller.fly(to: GlobeCamera(center: GeoCoordinate(latitude: 46.6008, longitude: 11.7235),
                                           widthMeters: 3_200_000), duration: 7.2)
            withAnimation(.easeOut(duration: 0.9)) { coverOpacity = 0 }
            try? await Task.sleep(for: .seconds(5.6))
            withAnimation(.easeOut(duration: 0.6)) { showsDot = true }
            try? await Task.sleep(for: .seconds(1.0))
            StationProofTests.mark("dive", run.name)
            withAnimation(.easeInOut(duration: 1.6)) { dives = true }
            withAnimation(.easeOut(duration: 6.0)) { pushesIn = true }
            try? await Task.sleep(for: .seconds(1.7))
        }
        withAnimation(.easeOut(duration: 0.8)) { showsTitle = true }
    }

    private static func makeSnapshot(_ run: ProofRun) async -> UIImage? {
        let options = MKMapSnapshotter.Options()
        options.camera = MKMapCamera(lookingAtCenter: ProofStation.standpoint, fromDistance: 1_200, pitch: 78,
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
