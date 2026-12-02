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

// MARK: - The whole film, second version (Fuchs 2.12. 04:22: „Ich würde von viel weiter oben beginnen und dann an
// die Stelle zoomen, nur soweit bis sie erkennbar ist. Dann erst wieder raus. So erkennt man die Strecken ja nicht
// wirklich. Unten ist auch das Logo angeschnitten“; 04:34 „Will es so schnell wie möglich sehen“).
// The film starts 1,500 km above the Alps with the trip's name, zooms down to each place only until it can be
// recognised (3.3 to 4.5 km, the pitch under Apple's 35° cap above 2,620 m), the photo grows out of its place and
// goes back into it as a small pin, and the camera rises until the line to the next place shows, the line growing
// with the flight. At the end it rises until the whole trip is seen. Each flight follows the path of van Wijk and Nuij
// (2003), the optimal "up, across, down" path of zooming maps, at a constant pace with soft starts and stops, worked
// out and simulated in the Karte container (plan2.py: zoom at most about once its size a second, turns at most 20° a
// second, every pitch under Apple's caps). The landings stay high because the blind check of the first version saw
// the ground far closer than planned at the Seceda. Apple's logo and legal link stay above the home indicator: the map
// gets the screen's bottom safe area as padding (the first version put them 13 points above the rounded corner).
// Photos (Wikimedia Commons, CC0, from the store photos of task A83):
//   pragser-wildsee.jpg „Pragser Wildsee, Italy (Unsplash PjpuXmX7DAA)“, Paul Gilmore,
//     https://commons.wikimedia.org/wiki/File:Pragser_Wildsee,_Italy_(Unsplash_PjpuXmX7DAA).jpg, sha256 3f703c73…
//   drei-zinnen.jpg „Tre Cime di Lavaredo, Italy (Unsplash)“, marco forno,
//     https://commons.wikimedia.org/wiki/File:Tre_Cime_di_Lavaredo,_Italy_(Unsplash).jpg, sha256 a8c037d7…
// Days and heights from the sample trip of the drafts (reise.json); the photo of the Drei Zinnen is not one of its
// photos, so it shows the peak's height and the first day there.

private struct FilmPlace {
    let name: String
    let detail: String
    /// Where the camera lands and the photo opens.
    let aim: CLLocationCoordinate2D
    let photo: String
    /// The subject's column in the photo, as a share of its width.
    let subjectCenter: CGFloat
}

/// One camera position of a flight; `duration` is the time to reach it from the one before.
private struct FilmKey {
    let center: CLLocationCoordinate2D
    let distance: Double
    let pitch: Double
    let heading: Double
    let duration: Double

    init(_ latitude: Double, _ longitude: Double, _ distance: Double, _ pitch: Double, _ heading: Double, _ duration: Double) {
        center = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        self.distance = distance
        self.pitch = pitch
        self.heading = heading
        self.duration = duration
    }
}

private enum Film {
    static let home = CLLocationCoordinate2D(latitude: 48.1374, longitude: 11.5755)
    static let places = [
        FilmPlace(name: "Seceda", detail: "Tag 2 · 2.518 m", aim: CLLocationCoordinate2D(latitude: 46.6008, longitude: 11.7235),
                  photo: "seceda-2518", subjectCenter: 987.5 / 1_600),
        FilmPlace(name: "Pragser Wildsee", detail: "Tag 4 · 1.494 m", aim: CLLocationCoordinate2D(latitude: 46.6930, longitude: 12.0856),
                  photo: "pragser-wildsee", subjectCenter: 0.46),
        FilmPlace(name: "Drei Zinnen", detail: "Tag 6 · 2.999 m", aim: CLLocationCoordinate2D(latitude: 46.6187, longitude: 12.3046),
                  photo: "drei-zinnen", subjectCenter: 0.375)
    ]
    static let title = "Dolomiten"
    static let dates = "12. – 18. Juli 2025"
    static let numbers = "7 Tage · 3 Orte · 212 Fotos"
    /// The runs of the recording: the whole film at one and a half times the speed (it loads the map's tiles), then the
    /// film (2.0 s under the cover, 49.7 s of film).
    static let runs: [(name: String, speed: Double, seconds: Double)] = [("film-warmup", 1.5, 36), ("film", 1, 53)]

    /// 1,500 km above the Alps, north up, looking straight down.
    static var startCamera: MapCamera {
        MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: 47.37, longitude: 11.66), distance: 1_500_000, heading: 0, pitch: 0)
    }

    /// The keys of the four flights (latitude, longitude, distance, pitch, heading, seconds from the key before),
    /// from plan2.py in the Karte container; each flight starts where the one before ended.
    static let flights: [[FilmKey]] = [
        [
            FilmKey(47.35291, 11.66141, 1483964, 0.11, 0.00, 0.4091), FilmKey(47.25023, 11.66989, 1382992, 0.53, 0.00, 0.4091),
            FilmKey(47.05952, 11.68563, 1168591, 1.51, 0.00, 0.4091), FilmKey(46.86641, 11.70157, 894044, 3.08, 0.03, 0.4091),
            FilmKey(46.73795, 11.71218, 644723, 5.00, 0.46, 0.4091), FilmKey(46.67039, 11.71775, 460128, 6.98, 1.68, 0.4091),
            FilmKey(46.63605, 11.72059, 327784, 8.97, 3.94, 0.4091), FilmKey(46.61863, 11.72203, 233288, 10.96, 7.35, 0.4091),
            FilmKey(46.60982, 11.72276, 165956, 12.96, 11.87, 0.4091), FilmKey(46.60536, 11.72312, 118029, 14.96, 17.37, 0.4091),
            FilmKey(46.60310, 11.72331, 83933, 16.95, 23.66, 0.4091), FilmKey(46.60196, 11.72340, 59683, 18.95, 30.45, 0.4091),
            FilmKey(46.60138, 11.72345, 42438, 20.95, 37.45, 0.4091), FilmKey(46.60109, 11.72348, 30176, 22.95, 44.34, 0.4091),
            FilmKey(46.60094, 11.72349, 21456, 24.95, 50.81, 0.4091), FilmKey(46.60087, 11.72349, 15256, 26.95, 56.58, 0.4091),
            FilmKey(46.60083, 11.72350, 10848, 28.95, 61.41, 0.4091), FilmKey(46.60081, 11.72350, 7767, 30.91, 65.16, 0.4091),
            FilmKey(46.60080, 11.72350, 5879, 32.54, 67.76, 0.4091), FilmKey(46.60080, 11.72350, 4914, 33.59, 69.28, 0.4091),
            FilmKey(46.60080, 11.72350, 4553, 34.04, 69.90, 0.4091), FilmKey(46.60080, 11.72350, 4500, 34.11, 70.00, 0.4091),
            FilmKey(46.60080, 11.72350, 4327, 34.11, 72.75, 0.5000), FilmKey(46.60080, 11.72350, 4185, 34.11, 75.00, 0.5000)
        ],
        [
            FilmKey(46.60081, 11.72353, 4234, 34.47, 75.04, 0.3455), FilmKey(46.60086, 11.72374, 4564, 34.03, 75.26, 0.3455),
            FilmKey(46.60102, 11.72438, 5443, 32.99, 75.82, 0.3455), FilmKey(46.60142, 11.72595, 7146, 31.40, 76.80, 0.3455),
            FilmKey(46.60230, 11.72938, 9862, 29.51, 78.24, 0.3455), FilmKey(46.60399, 11.73604, 13578, 27.63, 80.16, 0.3455),
            FilmKey(46.60715, 11.74845, 18374, 25.86, 82.52, 0.3455), FilmKey(46.61276, 11.77047, 24099, 24.27, 85.27, 0.3455),
            FilmKey(46.62190, 11.80638, 29968, 22.99, 88.33, 0.3455), FilmKey(46.63494, 11.85758, 34359, 22.19, 91.61, 0.3455),
            FilmKey(46.65036, 11.91815, 35451, 22.01, 95.00, 0.3455), FilmKey(46.66504, 11.97581, 32705, 22.48, 98.39, 0.3455),
            FilmKey(46.67640, 12.02039, 27410, 23.52, 101.67, 0.3455), FilmKey(46.68384, 12.04963, 21454, 24.95, 104.73, 0.3455),
            FilmKey(46.68821, 12.06680, 16094, 26.64, 107.48, 0.3455), FilmKey(46.69062, 12.07624, 11786, 28.46, 109.84, 0.3455),
            FilmKey(46.69189, 12.08123, 8519, 30.37, 111.76, 0.3455), FilmKey(46.69254, 12.08378, 6158, 32.27, 113.20, 0.3455),
            FilmKey(46.69283, 12.08495, 4685, 33.87, 114.18, 0.3455), FilmKey(46.69295, 12.08542, 3927, 34.80, 114.74, 0.3455),
            FilmKey(46.69299, 12.08558, 3642, 34.80, 114.96, 0.3455), FilmKey(46.69300, 12.08560, 3600, 34.80, 115.00, 0.3455),
            FilmKey(46.69300, 12.08560, 3461, 34.80, 117.75, 0.5000), FilmKey(46.69300, 12.08560, 3348, 34.80, 120.00, 0.5000)
        ],
        [
            FilmKey(46.69299, 12.08562, 3382, 34.80, 120.00, 0.3091), FilmKey(46.69294, 12.08577, 3611, 34.80, 120.00, 0.3091),
            FilmKey(46.69280, 12.08620, 4209, 34.50, 120.03, 0.3091), FilmKey(46.69246, 12.08720, 5334, 33.11, 120.29, 0.3091),
            FilmKey(46.69177, 12.08921, 7060, 31.47, 121.02, 0.3091), FilmKey(46.69055, 12.09282, 9330, 29.83, 122.34, 0.3091),
            FilmKey(46.68845, 12.09903, 12174, 28.27, 124.31, 0.3091), FilmKey(46.68493, 12.10937, 15544, 26.84, 126.92, 0.3091),
            FilmKey(46.67941, 12.12566, 19163, 25.61, 130.13, 0.3091), FilmKey(46.67144, 12.14914, 22409, 24.70, 133.82, 0.3091),
            FilmKey(46.66130, 12.17903, 24394, 24.20, 137.85, 0.3091), FilmKey(46.65026, 12.21158, 24408, 24.20, 142.07, 0.3091),
            FilmKey(46.64010, 12.24153, 22446, 24.69, 146.31, 0.3091), FilmKey(46.63210, 12.26511, 19211, 25.60, 150.40, 0.3091),
            FilmKey(46.62654, 12.28149, 15592, 26.82, 154.17, 0.3091), FilmKey(46.62301, 12.29190, 12216, 28.25, 157.48, 0.3091),
            FilmKey(46.62089, 12.29816, 9364, 29.81, 160.22, 0.3091), FilmKey(46.61967, 12.30173, 7128, 31.41, 162.32, 0.3091),
            FilmKey(46.61907, 12.30352, 5645, 32.78, 163.77, 0.3091), FilmKey(46.61880, 12.30430, 4850, 33.67, 164.60, 0.3091),
            FilmKey(46.61871, 12.30456, 4545, 34.05, 164.95, 0.3091), FilmKey(46.61870, 12.30460, 4500, 34.11, 165.00, 0.3091),
            FilmKey(46.61870, 12.30460, 4327, 34.11, 167.75, 0.5000), FilmKey(46.61870, 12.30460, 4185, 34.11, 170.00, 0.5000)
        ],
        [
            FilmKey(46.61870, 12.30460, 4216, 34.51, 170.01, 0.2708), FilmKey(46.61871, 12.30460, 4429, 34.35, 170.05, 0.2708),
            FilmKey(46.61872, 12.30459, 4987, 33.96, 170.16, 0.2708), FilmKey(46.61876, 12.30457, 6038, 33.33, 170.35, 0.2708),
            FilmKey(46.61883, 12.30453, 7698, 32.54, 170.65, 0.2708), FilmKey(46.61895, 12.30447, 9964, 31.69, 171.04, 0.2708),
            FilmKey(46.61916, 12.30436, 12898, 30.84, 171.52, 0.2708), FilmKey(46.61951, 12.30418, 16696, 30.00, 172.10, 0.2708),
            FilmKey(46.62009, 12.30388, 21611, 29.15, 172.75, 0.2708), FilmKey(46.62106, 12.30337, 27969, 28.31, 173.47, 0.2708),
            FilmKey(46.62269, 12.30252, 36191, 27.46, 174.22, 0.2708), FilmKey(46.62542, 12.30110, 46814, 26.62, 175.00, 0.2708),
            FilmKey(46.62999, 12.29873, 60523, 25.78, 175.78, 0.2708), FilmKey(46.63761, 12.29476, 78176, 24.95, 176.53, 0.2708),
            FilmKey(46.65031, 12.28815, 100824, 24.12, 177.25, 0.2708), FilmKey(46.67138, 12.27718, 129706, 23.31, 177.90, 0.2708),
            FilmKey(46.70610, 12.25911, 166166, 22.53, 178.48, 0.2708), FilmKey(46.76270, 12.22965, 211427, 21.78, 178.96, 0.2708),
            FilmKey(46.85325, 12.18252, 266023, 21.10, 179.35, 0.2708), FilmKey(46.98412, 12.11441, 325064, 20.56, 179.65, 0.2708),
            FilmKey(47.12887, 12.03907, 374768, 20.22, 179.84, 0.2708), FilmKey(47.24030, 11.98107, 405579, 20.06, 179.95, 0.2708),
            FilmKey(47.29189, 11.95422, 418118, 20.01, 179.99, 0.2708), FilmKey(47.30000, 11.95000, 420000, 20.00, 180.00, 0.2708)
        ]
    ]

    /// How far the line has grown along its stretch, every 0.1 s from the start of each flight: with the camera on
    /// flights 1 and 2 (plan2.py), over the first 3.5 s of the opening, and during the rise at the end.
    static let growth: [[Double]] = [
        [
            0, 0.002, 0.009, 0.021, 0.036, 0.055, 0.078, 0.104, 0.133, 0.164, 0.198, 0.234, 0.272, 0.311, 0.352, 0.394, 0.436, 0.479,
            0.521, 0.564, 0.606, 0.648, 0.689, 0.728, 0.766, 0.802, 0.836, 0.867, 0.896, 0.922, 0.945, 0.964, 0.979, 0.991, 0.998, 1,
            1
        ],
        [
            0, 0, 0, 0, 0, 0, 0, 0.001, 0.001, 0.001, 0.002, 0.003, 0.004, 0.005, 0.007, 0.009, 0.012, 0.015, 0.019, 0.024, 0.03,
            0.037, 0.045, 0.055, 0.066, 0.081, 0.097, 0.116, 0.138, 0.164, 0.193, 0.226, 0.262, 0.303, 0.346, 0.391, 0.439, 0.489,
            0.538, 0.585, 0.633, 0.678, 0.719, 0.757, 0.791, 0.823, 0.85, 0.873, 0.894, 0.912, 0.927, 0.939, 0.95, 0.959, 0.966,
            0.973, 0.978, 0.982, 0.986, 0.989, 0.991, 0.993, 0.995, 0.996, 0.997, 0.998, 0.998, 0.999, 0.999, 0.999, 1, 1, 1, 1, 1,
            1, 1
        ],
        [
            0, 0, 0, 0, 0, 0, 0.001, 0.001, 0.002, 0.002, 0.004, 0.005, 0.007, 0.009, 0.011, 0.015, 0.019, 0.024, 0.029, 0.036,
            0.044, 0.054, 0.066, 0.079, 0.095, 0.114, 0.136, 0.16, 0.188, 0.22, 0.255, 0.294, 0.336, 0.381, 0.427, 0.474, 0.523,
            0.571, 0.617, 0.662, 0.705, 0.743, 0.779, 0.811, 0.84, 0.865, 0.887, 0.906, 0.922, 0.936, 0.948, 0.958, 0.967, 0.974,
            0.98, 0.984, 0.988, 0.991, 0.994, 0.996, 0.997, 0.998, 0.999, 0.999, 1, 1, 1, 1, 1
        ],
        [
            0, 0, 0, 0, 0, 0.001, 0.004, 0.009, 0.015, 0.023, 0.033, 0.044, 0.057, 0.072, 0.087, 0.104, 0.122, 0.141, 0.161, 0.183,
            0.205, 0.228, 0.251, 0.276, 0.301, 0.326, 0.352, 0.378, 0.405, 0.432, 0.459, 0.486, 0.514, 0.541, 0.568, 0.595, 0.622,
            0.648, 0.674, 0.699, 0.724, 0.749, 0.772, 0.795, 0.817, 0.839, 0.859, 0.878, 0.896, 0.913, 0.928, 0.943, 0.956, 0.967,
            0.977, 0.985, 0.991, 0.996, 0.999, 1, 1
        ]
    ]

    /// The line so far: home, each place reached, and the stretch of flight `leg` grown to `share` (the fourth flight
    /// grows the way back home).
    static func line(leg: Int, share: Double) -> [CLLocationCoordinate2D] {
        let stops = [home] + places.map(\.aim) + [home]
        let leg = min(max(leg, 0), stops.count - 2)
        let from = stops[leg]
        let to = stops[leg + 1]
        let tip = CLLocationCoordinate2D(latitude: from.latitude + share * (to.latitude - from.latitude),
                                         longitude: from.longitude + share * (to.longitude - from.longitude))
        return Array(stops.prefix(leg + 1)) + [tip]
    }

    /// The photo filling `screen` with its subject in the middle, never showing an edge of the photo.
    static func photoFrame(_ photo: CGSize, in screen: CGSize, subject: CGFloat) -> CGRect {
        guard photo.width > 0, photo.height > 0 else { return CGRect(origin: .zero, size: screen) }
        let fill = max(screen.width / photo.width, screen.height / photo.height)
        let width = photo.width * fill
        let height = photo.height * fill
        let x = min(0, max(screen.width - width, screen.width / 2 - subject * width))
        return CGRect(x: x, y: (screen.height - height) / 2, width: width, height: height)
    }
}

private struct FilmProofView: View {
    let name: String
    let photos: [UIImage]
    /// 1 for the film; the warm-up run plays it faster.
    let speed: Double

    @State private var position: MapCameraPosition = .camera(Film.startCamera)
    @State private var leg = 0
    @State private var flight = 0
    @State private var lineLeg = 0
    @State private var lineShare = 0.0
    @State private var coverOpacity = 1.0
    @State private var showsTitle = false
    /// The place's dot on the map, from the start of the flight to it.
    @State private var marked = [false, false, false]
    /// The photo's small pin on the map, after the photo went back into its place.
    @State private var visited = [false, false, false]
    @State private var shown = [false, false, false]
    @State private var opened = [false, false, false]
    @State private var pushed = [false, false, false]
    @State private var titled = [false, false, false]
    /// Where Apple's map draws the place on the screen when the photo opens and closes.
    @State private var pinPoint: [CGPoint?] = [nil, nil, nil]
    @State private var showsEnd = false
    @State private var mapProxy: MapProxy?
    @State private var cameraLog = CameraLog()

    var body: some View {
        GeometryReader { screen in
            ZStack {
                map(bottomInset: screen.safeAreaInsets.bottom)
                titleLayer
                photoLayer(0)
                photoLayer(1)
                photoLayer(2)
                endLayer
                ProofStation.cover
                    .opacity(coverOpacity)
            }
            .ignoresSafeArea()
        }
        .background(Color.black)
        .task { await play() }
    }

    private func map(bottomInset: CGFloat) -> some View {
        let k = Film.flights[leg]
        let speed = speed
        let line = Film.line(leg: lineLeg, share: lineShare)
        return MapReader { proxy in
            Map(position: $position, interactionModes: []) {
                MapPolyline(coordinates: line)
                    .stroke(Color.black.opacity(0.35), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: line)
                    .stroke(ProofStation.warm, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                Annotation("Zuhause", coordinate: Film.home, anchor: .center) {
                    Image(systemName: "house.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.black.opacity(0.8))
                        .frame(width: 22, height: 22)
                        .background(ProofStation.warmWhite, in: Circle())
                        .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                }
                .annotationTitles(.hidden)
                pin(0)
                pin(1)
                pin(2)
            }
            .mapStyle(.imagery(elevation: .realistic))
            .mapControlVisibility(.hidden)
            .safeAreaPadding(.bottom, bottomInset)
            .onMapCameraChange(frequency: .continuous) { context in
                cameraLog.note(context.camera, name)
            }
            .mapCameraKeyframeAnimator(trigger: flight) { _ in
                KeyframeTrack(\MapCamera.centerCoordinate) {
                    CubicKeyframe(k[0].center, duration: k[0].duration / speed)
                    CubicKeyframe(k[1].center, duration: k[1].duration / speed)
                    CubicKeyframe(k[2].center, duration: k[2].duration / speed)
                    CubicKeyframe(k[3].center, duration: k[3].duration / speed)
                    CubicKeyframe(k[4].center, duration: k[4].duration / speed)
                    CubicKeyframe(k[5].center, duration: k[5].duration / speed)
                    CubicKeyframe(k[6].center, duration: k[6].duration / speed)
                    CubicKeyframe(k[7].center, duration: k[7].duration / speed)
                    CubicKeyframe(k[8].center, duration: k[8].duration / speed)
                    CubicKeyframe(k[9].center, duration: k[9].duration / speed)
                    CubicKeyframe(k[10].center, duration: k[10].duration / speed)
                    CubicKeyframe(k[11].center, duration: k[11].duration / speed)
                    CubicKeyframe(k[12].center, duration: k[12].duration / speed)
                    CubicKeyframe(k[13].center, duration: k[13].duration / speed)
                    CubicKeyframe(k[14].center, duration: k[14].duration / speed)
                    CubicKeyframe(k[15].center, duration: k[15].duration / speed)
                    CubicKeyframe(k[16].center, duration: k[16].duration / speed)
                    CubicKeyframe(k[17].center, duration: k[17].duration / speed)
                    CubicKeyframe(k[18].center, duration: k[18].duration / speed)
                    CubicKeyframe(k[19].center, duration: k[19].duration / speed)
                    CubicKeyframe(k[20].center, duration: k[20].duration / speed)
                    CubicKeyframe(k[21].center, duration: k[21].duration / speed)
                    CubicKeyframe(k[22].center, duration: k[22].duration / speed)
                    CubicKeyframe(k[23].center, duration: k[23].duration / speed)
                }
                KeyframeTrack(\MapCamera.distance) {
                    CubicKeyframe(k[0].distance, duration: k[0].duration / speed)
                    CubicKeyframe(k[1].distance, duration: k[1].duration / speed)
                    CubicKeyframe(k[2].distance, duration: k[2].duration / speed)
                    CubicKeyframe(k[3].distance, duration: k[3].duration / speed)
                    CubicKeyframe(k[4].distance, duration: k[4].duration / speed)
                    CubicKeyframe(k[5].distance, duration: k[5].duration / speed)
                    CubicKeyframe(k[6].distance, duration: k[6].duration / speed)
                    CubicKeyframe(k[7].distance, duration: k[7].duration / speed)
                    CubicKeyframe(k[8].distance, duration: k[8].duration / speed)
                    CubicKeyframe(k[9].distance, duration: k[9].duration / speed)
                    CubicKeyframe(k[10].distance, duration: k[10].duration / speed)
                    CubicKeyframe(k[11].distance, duration: k[11].duration / speed)
                    CubicKeyframe(k[12].distance, duration: k[12].duration / speed)
                    CubicKeyframe(k[13].distance, duration: k[13].duration / speed)
                    CubicKeyframe(k[14].distance, duration: k[14].duration / speed)
                    CubicKeyframe(k[15].distance, duration: k[15].duration / speed)
                    CubicKeyframe(k[16].distance, duration: k[16].duration / speed)
                    CubicKeyframe(k[17].distance, duration: k[17].duration / speed)
                    CubicKeyframe(k[18].distance, duration: k[18].duration / speed)
                    CubicKeyframe(k[19].distance, duration: k[19].duration / speed)
                    CubicKeyframe(k[20].distance, duration: k[20].duration / speed)
                    CubicKeyframe(k[21].distance, duration: k[21].duration / speed)
                    CubicKeyframe(k[22].distance, duration: k[22].duration / speed)
                    CubicKeyframe(k[23].distance, duration: k[23].duration / speed)
                }
                KeyframeTrack(\MapCamera.pitch) {
                    CubicKeyframe(k[0].pitch, duration: k[0].duration / speed)
                    CubicKeyframe(k[1].pitch, duration: k[1].duration / speed)
                    CubicKeyframe(k[2].pitch, duration: k[2].duration / speed)
                    CubicKeyframe(k[3].pitch, duration: k[3].duration / speed)
                    CubicKeyframe(k[4].pitch, duration: k[4].duration / speed)
                    CubicKeyframe(k[5].pitch, duration: k[5].duration / speed)
                    CubicKeyframe(k[6].pitch, duration: k[6].duration / speed)
                    CubicKeyframe(k[7].pitch, duration: k[7].duration / speed)
                    CubicKeyframe(k[8].pitch, duration: k[8].duration / speed)
                    CubicKeyframe(k[9].pitch, duration: k[9].duration / speed)
                    CubicKeyframe(k[10].pitch, duration: k[10].duration / speed)
                    CubicKeyframe(k[11].pitch, duration: k[11].duration / speed)
                    CubicKeyframe(k[12].pitch, duration: k[12].duration / speed)
                    CubicKeyframe(k[13].pitch, duration: k[13].duration / speed)
                    CubicKeyframe(k[14].pitch, duration: k[14].duration / speed)
                    CubicKeyframe(k[15].pitch, duration: k[15].duration / speed)
                    CubicKeyframe(k[16].pitch, duration: k[16].duration / speed)
                    CubicKeyframe(k[17].pitch, duration: k[17].duration / speed)
                    CubicKeyframe(k[18].pitch, duration: k[18].duration / speed)
                    CubicKeyframe(k[19].pitch, duration: k[19].duration / speed)
                    CubicKeyframe(k[20].pitch, duration: k[20].duration / speed)
                    CubicKeyframe(k[21].pitch, duration: k[21].duration / speed)
                    CubicKeyframe(k[22].pitch, duration: k[22].duration / speed)
                    CubicKeyframe(k[23].pitch, duration: k[23].duration / speed)
                }
                KeyframeTrack(\MapCamera.heading) {
                    CubicKeyframe(k[0].heading, duration: k[0].duration / speed)
                    CubicKeyframe(k[1].heading, duration: k[1].duration / speed)
                    CubicKeyframe(k[2].heading, duration: k[2].duration / speed)
                    CubicKeyframe(k[3].heading, duration: k[3].duration / speed)
                    CubicKeyframe(k[4].heading, duration: k[4].duration / speed)
                    CubicKeyframe(k[5].heading, duration: k[5].duration / speed)
                    CubicKeyframe(k[6].heading, duration: k[6].duration / speed)
                    CubicKeyframe(k[7].heading, duration: k[7].duration / speed)
                    CubicKeyframe(k[8].heading, duration: k[8].duration / speed)
                    CubicKeyframe(k[9].heading, duration: k[9].duration / speed)
                    CubicKeyframe(k[10].heading, duration: k[10].duration / speed)
                    CubicKeyframe(k[11].heading, duration: k[11].duration / speed)
                    CubicKeyframe(k[12].heading, duration: k[12].duration / speed)
                    CubicKeyframe(k[13].heading, duration: k[13].duration / speed)
                    CubicKeyframe(k[14].heading, duration: k[14].duration / speed)
                    CubicKeyframe(k[15].heading, duration: k[15].duration / speed)
                    CubicKeyframe(k[16].heading, duration: k[16].duration / speed)
                    CubicKeyframe(k[17].heading, duration: k[17].duration / speed)
                    CubicKeyframe(k[18].heading, duration: k[18].duration / speed)
                    CubicKeyframe(k[19].heading, duration: k[19].duration / speed)
                    CubicKeyframe(k[20].heading, duration: k[20].duration / speed)
                    CubicKeyframe(k[21].heading, duration: k[21].duration / speed)
                    CubicKeyframe(k[22].heading, duration: k[22].duration / speed)
                    CubicKeyframe(k[23].heading, duration: k[23].duration / speed)
                }
            }
            .onAppear { mapProxy = proxy }
        }
    }

    /// Before the visit a small dot shows where the line is going; after it, the photo's pin stays on the map.
    @MapContentBuilder
    private func pin(_ index: Int) -> some MapContent {
        let place = Film.places[index]
        if visited[index] {
            Annotation(place.name, coordinate: place.aim, anchor: .center) {
                PhotoCrop(photo: photos[index], subject: place.subjectCenter)
                    .frame(width: 34, height: 34)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(ProofStation.warmWhite, lineWidth: 2))
                    .shadow(color: .black.opacity(0.4), radius: 4, y: 1)
            }
            .annotationTitles(.hidden)
        }
        if marked[index] && !visited[index] {
            Annotation(place.name, coordinate: place.aim, anchor: .center) {
                Circle()
                    .fill(ProofStation.warm)
                    .frame(width: 12, height: 12)
                    .overlay(Circle().stroke(ProofStation.warmWhite, lineWidth: 2))
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
            }
            .annotationTitles(.hidden)
        }
    }

    /// The trip's name high on the map at the start, never near Apple's logo or its legal link at the bottom.
    private var titleLayer: some View {
        VStack {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Film.title)
                        .font(.system(size: 34, weight: .semibold))
                    Text(Film.dates)
                        .font(.system(size: 17))
                }
                .foregroundStyle(ProofStation.warmWhite)
                .shadow(color: .black.opacity(0.55), radius: 8, y: 1)
                Spacer()
            }
            Spacer()
        }
        .padding(.top, 64)
        .padding(.leading, 24)
        .opacity(showsTitle ? 1 : 0)
    }

    /// The photo grows out of its place on the map until it fills the screen, moves slowly forward, and goes back
    /// into its place as a small pin. Place and day are on the photo only.
    private func photoLayer(_ index: Int) -> some View {
        let place = Film.places[index]
        return GeometryReader { proxy in
            let screen = CGRect(origin: .zero, size: proxy.size)
            let point = pinPoint[index] ?? CGPoint(x: screen.midX, y: screen.midY)
            let open = opened[index]
            let box = open ? screen : CGRect(x: point.x - 17, y: point.y - 17, width: 34, height: 34)
            ZStack(alignment: .bottomLeading) {
                PhotoCrop(photo: photos[index], subject: place.subjectCenter)
                    .scaleEffect(pushed[index] ? 1.05 : 1.0)
                titleOverlay(place)
                    .opacity(titled[index] ? 1 : 0)
            }
            .frame(width: box.width, height: box.height)
            .clipShape(RoundedRectangle(cornerRadius: open ? 0 : 17, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: open ? 0 : 17, style: .continuous)
                    .stroke(ProofStation.warmWhite, lineWidth: open ? 0 : 2)
            )
            .position(x: box.midX, y: box.midY)
        }
        .opacity(shown[index] ? 1 : 0)
    }

    private func titleOverlay(_ place: FilmPlace) -> some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [.clear, .black.opacity(0.42)], startPoint: UnitPoint(x: 0.5, y: 0.55), endPoint: .bottom)
            VStack(alignment: .leading, spacing: 4) {
                Text(place.name)
                    .font(.system(size: 34, weight: .semibold))
                Text(place.detail)
                    .font(.system(size: 17))
            }
            .foregroundStyle(ProofStation.warmWhite)
            .shadow(color: .black.opacity(0.35), radius: 8, y: 1)
            .padding(.leading, 24)
            .padding(.bottom, 72)
        }
    }

    /// The end on Apple's map: the trip in numbers and the two buttons, above Apple's logo and legal link.
    private var endLayer: some View {
        VStack(spacing: 18) {
            Spacer()
            Text(Film.numbers)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(ProofStation.warmWhite)
                .shadow(color: .black.opacity(0.6), radius: 10, y: 1)
            HStack(spacing: 12) {
                Text("Als Album anlegen")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.85))
                    .padding(.horizontal, 22)
                    .frame(height: 50)
                    .background(ProofStation.warm, in: Capsule())
                Text("Nochmal")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ProofStation.warmWhite)
                    .padding(.horizontal, 22)
                    .frame(height: 50)
                    .background(Color.black.opacity(0.35), in: Capsule())
                    .overlay(Capsule().stroke(ProofStation.warmWhite.opacity(0.6), lineWidth: 1))
            }
        }
        .padding(.bottom, 110)
        .frame(maxWidth: .infinity)
        .opacity(showsEnd ? 1 : 0)
    }

    private func fly(_ index: Int) {
        StationProofTests.mark("flight leg=\(index)", name)
        flight += 1
        grow(index)
    }

    /// The line grows along the stretch of flight `index`, ten steps a second.
    private func grow(_ index: Int) {
        lineLeg = index
        lineShare = 0
        let shares = Film.growth[index]
        let start = ContinuousClock.now
        let speed = speed
        Task { @MainActor in
            for (step, share) in shares.enumerated() {
                try? await Task.sleep(until: start.advanced(by: .seconds(Double(step) * 0.1 / speed)), clock: .continuous)
                lineShare = share
            }
        }
    }

    /// Notes where Apple's map draws the place, so that the photo grows out of exactly there.
    private func land(_ index: Int) {
        let point = mapProxy?.convert(Film.places[index].aim, to: .global)
        pinPoint[index] = point
        let spot = point.map { "x=\(Int($0.x)) y=\(Int($0.y))" } ?? "none"
        StationProofTests.mark("land leg=\(index) pin \(spot)", name)
    }

    private func open(_ index: Int) {
        StationProofTests.mark("open leg=\(index)", name)
        marked[index] = false
        shown[index] = true
        withAnimation(.smooth(duration: 0.9 / speed)) { opened[index] = true }
        withAnimation(.timingCurve(0.12, 0.49, 0.35, 1.0, duration: 4.6 / speed)) { pushed[index] = true }
    }

    private func close(_ index: Int) {
        StationProofTests.mark("close leg=\(index)", name)
        if let point = mapProxy?.convert(Film.places[index].aim, to: .global) {
            pinPoint[index] = point
        }
        withAnimation(.easeIn(duration: 0.25 / speed)) { titled[index] = false }
        withAnimation(.smooth(duration: 0.8 / speed)) {
            opened[index] = false
            pushed[index] = false
        }
    }

    /// The photo is back in its place: its pin stays on the map.
    private func settle(_ index: Int) {
        visited[index] = true
        shown[index] = false
    }

    private func play() async {
        // The tiles of the first picture load under the cover.
        try? await Task.sleep(for: .seconds(2.0 / speed))
        let zero = ContinuousClock.now
        let speed = speed
        func at(_ seconds: Double) async {
            try? await Task.sleep(until: zero.advanced(by: .seconds(seconds / speed)), clock: .continuous)
        }
        withAnimation(.easeOut(duration: 0.8 / speed)) { coverOpacity = 0 }
        await at(0.3)
        withAnimation(.easeOut(duration: 0.6 / speed)) { showsTitle = true }
        await at(0.8)
        fly(0)
        await at(2.5)
        withAnimation(.easeOut(duration: 0.4 / speed)) { marked[0] = true }
        await at(3.6)
        withAnimation(.easeIn(duration: 0.5 / speed)) { showsTitle = false }
        // The three places: landing (each flight ends with 1 s of slow drift), the photo out of its place and back
        // into it, then on to the next place or up to the whole trip.
        let times: [(land: Double, flyOn: Double)] = [(10.2, 15.4), (23.4, 28.6), (35.8, 41.0)]
        for (index, time) in times.enumerated() {
            await at(time.land)
            land(index)
            await at(time.land + 0.4)
            open(index)
            await at(time.land + 1.2)
            withAnimation(.easeOut(duration: 0.6 / speed)) { titled[index] = true }
            await at(time.land + 1.4)
            leg = index + 1
            await at(time.land + 4.4)
            close(index)
            await at(time.flyOn)
            settle(index)
            fly(index + 1)
            if index < 2 {
                withAnimation(.easeOut(duration: 0.4 / speed)) { marked[index + 1] = true }
            }
        }
        await at(46.2)
        withAnimation(.easeOut(duration: 0.8 / speed)) { showsEnd = true }
        StationProofTests.mark("end card", name)
    }
}

/// The photo filling its frame with its subject in the middle.
private struct PhotoCrop: View {
    let photo: UIImage
    let subject: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let frame = Film.photoFrame(photo.size, in: proxy.size, subject: subject)
            Image(uiImage: photo)
                .resizable()
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
        }
    }
}

@MainActor
final class StationProofTests: XCTestCase {
    /// The film's runs, each after a black slate; the workflow records the simulator's screen and cuts at the slates.
    /// (The station alone: `StationProofView`.) The first recording of the whole film (7733f8f6, run 46798125489)
    /// lost the simulator's picture after 28 s, although the test and Apple's camera ran on to the end; so this one
    /// logs the app's state each second and every change of it.
    func testWholeFilm() async throws {
        let photos = try Film.places.map { place in
            try XCTUnwrap(Self.photo(named: place.photo), "The photo \(place.photo).jpg next to this file could not be read")
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = ProofHost(rootView: AnyView(ProofSlate(label: "start")))
        window.makeKeyAndVisible()
        let events: [Notification.Name] = [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification,
                                           UIApplication.didBecomeActiveNotification, UIApplication.didReceiveMemoryWarningNotification,
                                           UIScene.willDeactivateNotification, UIScene.didEnterBackgroundNotification]
        let observers = events.map { event in
            NotificationCenter.default.addObserver(forName: event, object: nil, queue: .main) { _ in
                StationProofTests.mark("event \(event.rawValue)", "app")
            }
        }
        defer {
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
        }
        for (index, run) in Film.runs.enumerated() {
            window.rootViewController = ProofHost(rootView: AnyView(ProofSlate(label: "\(index) \(run.name)")))
            Self.mark("slate run=\(index)", run.name)
            try await Task.sleep(for: .seconds(1.5))
            let view = FilmProofView(name: run.name, photos: photos, speed: run.speed)
            window.rootViewController = ProofHost(rootView: AnyView(view))
            Self.mark("start run=\(index)", run.name)
            let started = Date()
            while true {
                let left = run.seconds - Date().timeIntervalSince(started)
                if left <= 0 { break }
                try await Task.sleep(for: .seconds(min(1, left)))
                Self.mark("state app=\(UIApplication.shared.applicationState.rawValue) scene=\(scene.activationState.rawValue) "
                          + "key=\(window.isKeyWindow) hidden=\(window.isHidden)", run.name)
            }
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

    private static func photo(named name: String) -> UIImage? {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        if let image = UIImage(contentsOfFile: here.appendingPathComponent("\(name).jpg").path) { return image }
        let bundled = Bundle(for: StationProofTests.self).url(forResource: name, withExtension: "jpg")
        return bundled.flatMap { UIImage(contentsOfFile: $0.path) }
    }
}
