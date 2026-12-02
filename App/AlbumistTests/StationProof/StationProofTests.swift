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

// MARK: - The whole film (Fuchs 2.12. 03:26 „Ich brauche da mal ein ganzes Video“, 03:28 „Mach es so schnell es
// geht“, 03:30 „Mit Start und Ende“): the sample trip of the drafts as one film, in the app version (Apple's map).
// Start high over the home city with the date, a high flight over the Alps with „München → Gröden“, three places
// each ending in its photo with place and time, and at the end the camera rises until the whole line from home to
// home is seen, with the trip in numbers and the two buttons (only shown, not working).
// „Gipfel als Brücke“ (blind check 2.12. 03:15): each flight ends 800 m from the place, where Apple's map is still
// sharp, with the place in the middle of the screen, and the photo takes over there and brings the sky. Every pitch
// stays under Apple's caps of the fourth recording (35° above about 2,620 m, 60° above about 1,290 m, 70° below),
// also when the camera rises at the end. Between two places the camera moves under the photo to the next approach,
// which then starts already in motion as the photo fades.
// A quick preview: no flat hop between the places, no pane in the landscape, no calm version yet.
// Photos (Wikimedia Commons, CC0, from the store photos of task A83):
//   pragser-wildsee.jpg „Pragser Wildsee, Italy (Unsplash PjpuXmX7DAA)“, Paul Gilmore,
//     https://commons.wikimedia.org/wiki/File:Pragser_Wildsee,_Italy_(Unsplash_PjpuXmX7DAA).jpg, sha256 3f703c73…
//   drei-zinnen.jpg „Tre Cime di Lavaredo, Italy (Unsplash)“, marco forno,
//     https://commons.wikimedia.org/wiki/File:Tre_Cime_di_Lavaredo,_Italy_(Unsplash).jpg, sha256 a8c037d7…
// Places, times and headings are set for the sample trip, not read from the photos.

private struct FilmPlace {
    let name: String
    let detail: String
    /// What the camera looks at when it lands: the subject of the photo.
    let aim: CLLocationCoordinate2D
    /// The photo's direction of view.
    let heading: Double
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
}

/// One flight: always 18 keys (the keyframe tracks below have 18 places; shorter flights repeat their last key).
private struct FilmLeg {
    let keys: [FilmKey]
    /// The speed the flight already has as it starts (per second).
    let centerVelocity: CLLocationCoordinate2D
    let distanceVelocity: Double
}

private enum Film {
    static let home = CLLocationCoordinate2D(latitude: 48.1374, longitude: 11.5755)
    static let places = [
        FilmPlace(name: "Seceda", detail: "2.518 m · 07:58", aim: CLLocationCoordinate2D(latitude: 46.6008, longitude: 11.7235),
                  heading: 70, photo: "seceda-2518", subjectCenter: 987.5 / 1_600),
        FilmPlace(name: "Pragser Wildsee", detail: "06:12 · dein frühester Morgen",
                  aim: CLLocationCoordinate2D(latitude: 46.6930, longitude: 12.0856), heading: 175, photo: "pragser-wildsee",
                  subjectCenter: 0.46),
        FilmPlace(name: "Drei Zinnen", detail: "2.999 m · 18:40", aim: CLLocationCoordinate2D(latitude: 46.6187, longitude: 12.3046),
                  heading: 52, photo: "drei-zinnen", subjectCenter: 0.375)
    ]
    static let date = "Sa, 12. Juli · 07:40"
    static let caption = "München → Gröden · 235 km"
    static let numbers = "7 Tage · 3 Orte · 560 km"
    /// Each approach starts 6 km before its place, along the photo's direction of view.
    static let back = 6_000.0
    /// The runs of the recording: the whole film is 48.5 s on screen with the 2.5 s under the cover, the rest from the
    /// photo of the Pragser Wildsee 21.5 s (2.5 s under the photo, 14.5 s to the end card, then the end card).
    static let runs: [(name: String, fromLeg: Int, seconds: Double)] = [("teil2-warmup", 2, 21.5), ("teil2", 2, 21.5)]

    /// High over the home city, looking south to the Alps.
    static var homeCamera: MapCamera {
        MapCamera(centerCoordinate: home, distance: 70_000, heading: 180, pitch: 15)
    }

    static func offset(_ from: CLLocationCoordinate2D, _ meters: Double, bearing: Double) -> CLLocationCoordinate2D {
        let angle = bearing * .pi / 180
        return CLLocationCoordinate2D(latitude: from.latitude + meters * cos(angle) / 111_320,
                                      longitude: from.longitude + meters * sin(angle) / (111_320 * cos(from.latitude * .pi / 180)))
    }

    static func start(_ place: FilmPlace) -> CLLocationCoordinate2D {
        offset(place.aim, back, bearing: place.heading + 180)
    }

    static func along(_ place: FilmPlace, _ share: Double) -> CLLocationCoordinate2D {
        let from = start(place)
        return CLLocationCoordinate2D(latitude: from.latitude + share * (place.aim.latitude - from.latitude),
                                      longitude: from.longitude + share * (place.aim.longitude - from.longitude))
    }

    // The approach of the fourth recording at two thirds of Fable's size (13.3 km to 800 m), keys at 1; 2; 3; 4; 5;
    // 5.5; …; 8.5 s: the way in step with the distance, the turn into the photo's direction done at 8.0 s.
    static let shares = [0.39, 0.64, 0.80, 0.90, 0.96, 0.98, 0.989, 0.994, 0.997, 0.998, 0.999, 1.0]
    static let distances: [Double] = [8_495, 5_413, 3_449, 2_197, 1_400, 1_169, 1_030, 941, 883, 845, 818, 800]
    static let pitches = [35, 35, 35, 35.5, 42.2, 47.5, 53.2, 58.8, 63.5, 66.8, 68.0, 68.0]
    static let turns = [26, 26, 25.7, 23, 16.8, 13, 9.2, 5.6, 2.7, 0.7, 0, 0]
    static let durations: [Double] = [1, 1, 1, 1, 1, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5]

    static func approach(_ place: FilmPlace, from first: Int, turning sign: Double) -> [FilmKey] {
        (first..<shares.count).map { i in
            FilmKey(center: along(place, shares[i]), distance: distances[i], pitch: pitches[i],
                    heading: place.heading + sign * turns[i], duration: durations[i])
        }
    }

    /// Where the second and third approach start: at its second key (5.4 km), moving.
    static func entryCamera(_ place: FilmPlace) -> MapCamera {
        MapCamera(centerCoordinate: along(place, shares[1]), distance: distances[1], heading: place.heading - turns[1],
                  pitch: pitches[1])
    }

    /// The whole trip from above, the line in the upper part of the screen.
    static var overview: MapCamera {
        MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: 46.95, longitude: 11.94), distance: 320_000, heading: 0,
                  pitch: 15)
    }

    static func padded(_ keys: [FilmKey]) -> [FilmKey] {
        guard let last = keys.last else { return keys }
        let hold = FilmKey(center: last.center, distance: last.distance, pitch: last.pitch, heading: last.heading, duration: 0.01)
        return keys + Array(repeating: hold, count: max(0, 18 - keys.count))
    }

    static func leg(_ index: Int) -> FilmLeg {
        switch index {
        case 0:
            // From home over the Alps (6.4 s, worked out in the Karte container so that the way, the height and the
            // turn flow into the approach without a jolt), then the approach to the Seceda.
            let seceda = places[0]
            let intro = [
                FilmKey(center: CLLocationCoordinate2D(latitude: 47.85513, longitude: 11.57565), distance: 78_000, pitch: 17,
                        heading: 177, duration: 1),
                FilmKey(center: CLLocationCoordinate2D(latitude: 47.53514, longitude: 11.57733), distance: 84_000, pitch: 20,
                        heading: 166, duration: 1),
                FilmKey(center: CLLocationCoordinate2D(latitude: 47.21306, longitude: 11.58240), distance: 74_000, pitch: 24,
                        heading: 150, duration: 1),
                FilmKey(center: CLLocationCoordinate2D(latitude: 46.92455, longitude: 11.59269), distance: 52_000, pitch: 29,
                        heading: 130, duration: 1),
                FilmKey(center: CLLocationCoordinate2D(latitude: 46.70525, longitude: 11.61006), distance: 30_000, pitch: 33.5,
                        heading: 110, duration: 1),
                FilmKey(center: start(seceda), distance: 13_333, pitch: 35, heading: seceda.heading + turns[0], duration: 1.4)
            ]
            return FilmLeg(keys: padded(intro + approach(seceda, from: 0, turning: 1)),
                           centerVelocity: CLLocationCoordinate2D(latitude: -0.2515, longitude: 0), distanceVelocity: 0)
        case 1, 2:
            let place = places[index]
            let before = along(place, shares[0])
            let after = along(place, shares[2])
            return FilmLeg(keys: padded(approach(place, from: 2, turning: -1)),
                           centerVelocity: CLLocationCoordinate2D(latitude: (after.latitude - before.latitude) / 2,
                                                                  longitude: (after.longitude - before.longitude) / 2),
                           distanceVelocity: (distances[2] - distances[0]) / 2)
        default:
            // The end (7.5 s): from the last place up until the whole trip is seen, the pitch lowered before each cap,
            // slowing down at the top.
            let place = places[2]
            let target = overview
            let steps: [(Double, Double, Double)] = [
                (900, 64, 52), (1_100, 57, 51), (1_550, 47, 48), (2_300, 33.5, 43), (3_700, 29, 37), (6_800, 26.5, 30),
                (13_500, 24.5, 23), (28_000, 22.5, 16), (57_000, 20.5, 10), (108_000, 18.5, 5), (180_000, 16.5, 2),
                (240_000, 15.6, 0.6), (285_000, 15.2, 0.2), (310_000, 15.05, 0), (320_000, 15, 0)
            ]
            let keys = steps.map { step in
                let (distance, pitch, heading) = step
                let share = (distance - 800) / (target.distance - 800)
                let center = CLLocationCoordinate2D(
                    latitude: place.aim.latitude + share * (target.centerCoordinate.latitude - place.aim.latitude),
                    longitude: place.aim.longitude + share * (target.centerCoordinate.longitude - place.aim.longitude))
                return FilmKey(center: center, distance: distance, pitch: pitch, heading: heading, duration: 0.5)
            }
            return FilmLeg(keys: padded(keys), centerVelocity: CLLocationCoordinate2D(latitude: 0, longitude: 0),
                           distanceVelocity: 0)
        }
    }

    /// The line so far: home, then each place reached, and at the end back home.
    static func line(upTo leg: Int) -> [CLLocationCoordinate2D] {
        var points = [home]
        for place in places.prefix(min(leg, 2) + 1) {
            points += [start(place), place.aim]
        }
        if leg >= 3 { points.append(home) }
        return points
    }

    /// The photo filling the screen with its subject in the middle, never showing an edge of the photo.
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
    /// 0: the whole film. 2: the rest from the photo of the Pragser Wildsee on, which starts on that photo (title and
    /// push-in done) with the camera already at the next approach, exactly as the whole film shows it at 26.4 s.
    let startLeg: Int

    @State private var position: MapCameraPosition
    @State private var leg: Int
    @State private var flight = 0
    @State private var coverOpacity: Double
    @State private var showsDate = false
    @State private var showsCaption = false
    @State private var shown: [Bool]
    @State private var pushed: [Bool]
    @State private var titled: [Bool]
    @State private var showsEnd = false
    @State private var cameraLog = CameraLog()

    init(name: String, photos: [UIImage], fromLeg startLeg: Int = 0) {
        self.name = name
        self.photos = photos
        self.startLeg = startLeg
        let rest = startLeg == 2
        _position = State(initialValue: .camera(rest ? Film.entryCamera(Film.places[2]) : Film.homeCamera))
        _leg = State(initialValue: rest ? 2 : 0)
        _coverOpacity = State(initialValue: rest ? 0 : 1)
        _shown = State(initialValue: [false, rest, false])
        _pushed = State(initialValue: [false, rest, false])
        _titled = State(initialValue: [false, rest, false])
    }

    var body: some View {
        ZStack {
            map
            textLayer(Film.date, size: 17, visible: showsDate)
            textLayer(Film.caption, size: 15, visible: showsCaption)
            photoLayer(0)
            photoLayer(1)
            photoLayer(2)
            endLayer
            ProofStation.cover
                .opacity(coverOpacity)
        }
        .ignoresSafeArea()
        .background(Color.black)
        .task { await play() }
    }

    private var map: some View {
        let plan = Film.leg(leg)
        let k = plan.keys
        let line = Film.line(upTo: leg)
        return Map(position: $position, interactionModes: []) {
            if leg >= 3 {
                MapPolyline(coordinates: line)
                    .stroke(ProofStation.warm.opacity(0.35), style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
            }
            MapPolyline(coordinates: line)
                .stroke(ProofStation.warm, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
        .mapStyle(.imagery(elevation: .realistic))
        .mapControlVisibility(.hidden)
        .onMapCameraChange(frequency: .continuous) { context in
            cameraLog.note(context.camera, name)
        }
        .mapCameraKeyframeAnimator(trigger: flight) { _ in
            KeyframeTrack(\MapCamera.centerCoordinate) {
                CubicKeyframe(k[0].center, duration: k[0].duration, startVelocity: plan.centerVelocity)
                CubicKeyframe(k[1].center, duration: k[1].duration)
                CubicKeyframe(k[2].center, duration: k[2].duration)
                CubicKeyframe(k[3].center, duration: k[3].duration)
                CubicKeyframe(k[4].center, duration: k[4].duration)
                CubicKeyframe(k[5].center, duration: k[5].duration)
                CubicKeyframe(k[6].center, duration: k[6].duration)
                CubicKeyframe(k[7].center, duration: k[7].duration)
                CubicKeyframe(k[8].center, duration: k[8].duration)
                CubicKeyframe(k[9].center, duration: k[9].duration)
                CubicKeyframe(k[10].center, duration: k[10].duration)
                CubicKeyframe(k[11].center, duration: k[11].duration)
                CubicKeyframe(k[12].center, duration: k[12].duration)
                CubicKeyframe(k[13].center, duration: k[13].duration)
                CubicKeyframe(k[14].center, duration: k[14].duration)
                CubicKeyframe(k[15].center, duration: k[15].duration)
                CubicKeyframe(k[16].center, duration: k[16].duration)
                CubicKeyframe(k[17].center, duration: k[17].duration)
            }
            KeyframeTrack(\MapCamera.distance) {
                CubicKeyframe(k[0].distance, duration: k[0].duration, startVelocity: plan.distanceVelocity)
                CubicKeyframe(k[1].distance, duration: k[1].duration)
                CubicKeyframe(k[2].distance, duration: k[2].duration)
                CubicKeyframe(k[3].distance, duration: k[3].duration)
                CubicKeyframe(k[4].distance, duration: k[4].duration)
                CubicKeyframe(k[5].distance, duration: k[5].duration)
                CubicKeyframe(k[6].distance, duration: k[6].duration)
                CubicKeyframe(k[7].distance, duration: k[7].duration)
                CubicKeyframe(k[8].distance, duration: k[8].duration)
                CubicKeyframe(k[9].distance, duration: k[9].duration)
                CubicKeyframe(k[10].distance, duration: k[10].duration)
                CubicKeyframe(k[11].distance, duration: k[11].duration)
                CubicKeyframe(k[12].distance, duration: k[12].duration)
                CubicKeyframe(k[13].distance, duration: k[13].duration)
                CubicKeyframe(k[14].distance, duration: k[14].duration)
                CubicKeyframe(k[15].distance, duration: k[15].duration)
                CubicKeyframe(k[16].distance, duration: k[16].duration)
                CubicKeyframe(k[17].distance, duration: k[17].duration)
            }
            KeyframeTrack(\MapCamera.pitch) {
                CubicKeyframe(k[0].pitch, duration: k[0].duration)
                CubicKeyframe(k[1].pitch, duration: k[1].duration)
                CubicKeyframe(k[2].pitch, duration: k[2].duration)
                CubicKeyframe(k[3].pitch, duration: k[3].duration)
                CubicKeyframe(k[4].pitch, duration: k[4].duration)
                CubicKeyframe(k[5].pitch, duration: k[5].duration)
                CubicKeyframe(k[6].pitch, duration: k[6].duration)
                CubicKeyframe(k[7].pitch, duration: k[7].duration)
                CubicKeyframe(k[8].pitch, duration: k[8].duration)
                CubicKeyframe(k[9].pitch, duration: k[9].duration)
                CubicKeyframe(k[10].pitch, duration: k[10].duration)
                CubicKeyframe(k[11].pitch, duration: k[11].duration)
                CubicKeyframe(k[12].pitch, duration: k[12].duration)
                CubicKeyframe(k[13].pitch, duration: k[13].duration)
                CubicKeyframe(k[14].pitch, duration: k[14].duration)
                CubicKeyframe(k[15].pitch, duration: k[15].duration)
                CubicKeyframe(k[16].pitch, duration: k[16].duration)
                CubicKeyframe(k[17].pitch, duration: k[17].duration)
            }
            KeyframeTrack(\MapCamera.heading) {
                CubicKeyframe(k[0].heading, duration: k[0].duration)
                CubicKeyframe(k[1].heading, duration: k[1].duration)
                CubicKeyframe(k[2].heading, duration: k[2].duration)
                CubicKeyframe(k[3].heading, duration: k[3].duration)
                CubicKeyframe(k[4].heading, duration: k[4].duration)
                CubicKeyframe(k[5].heading, duration: k[5].duration)
                CubicKeyframe(k[6].heading, duration: k[6].duration)
                CubicKeyframe(k[7].heading, duration: k[7].duration)
                CubicKeyframe(k[8].heading, duration: k[8].duration)
                CubicKeyframe(k[9].heading, duration: k[9].duration)
                CubicKeyframe(k[10].heading, duration: k[10].duration)
                CubicKeyframe(k[11].heading, duration: k[11].duration)
                CubicKeyframe(k[12].heading, duration: k[12].duration)
                CubicKeyframe(k[13].heading, duration: k[13].duration)
                CubicKeyframe(k[14].heading, duration: k[14].duration)
                CubicKeyframe(k[15].heading, duration: k[15].duration)
                CubicKeyframe(k[16].heading, duration: k[16].duration)
                CubicKeyframe(k[17].heading, duration: k[17].duration)
            }
        }
    }

    /// Small type high on the map, never near Apple's logo or its legal link at the bottom.
    private func textLayer(_ text: String, size: CGFloat, visible: Bool) -> some View {
        VStack {
            HStack {
                Text(text)
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(ProofStation.warmWhite)
                    .shadow(color: .black.opacity(0.55), radius: 8, y: 1)
                Spacer()
            }
            Spacer()
        }
        .padding(.top, 64)
        .padding(.leading, 24)
        .opacity(visible ? 1 : 0)
    }

    /// The photo keeps the screen's size and is clipped there, its subject in the middle; it only ever moves forward.
    /// Place and time are on the photo only.
    private func photoLayer(_ index: Int) -> some View {
        let place = Film.places[index]
        let photo = photos[index]
        return ZStack(alignment: .bottomLeading) {
            GeometryReader { proxy in
                let frame = Film.photoFrame(photo.size, in: proxy.size, subject: place.subjectCenter)
                Image(uiImage: photo)
                    .resizable()
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
            }
            .scaleEffect(pushed[index] ? 1.04 : 1.0)
            .clipped()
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
            .opacity(titled[index] ? 1 : 0)
        }
        .opacity(shown[index] ? 1 : 0)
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
        .padding(.bottom, 100)
        .frame(maxWidth: .infinity)
        .opacity(showsEnd ? 1 : 0)
    }

    private func fly(_ index: Int) {
        StationProofTests.mark("flight leg=\(index)", name)
        flight += 1
    }

    private func dive(_ index: Int) {
        StationProofTests.mark("dive leg=\(index)", name)
        withAnimation(.easeInOut(duration: 0.35)) { shown[index] = true }
        withAnimation(.timingCurve(0.12, 0.49, 0.35, 1.0, duration: 3.2)) { pushed[index] = true }
    }

    /// Under the photo, the camera moves to the next approach and the line grows to the next place.
    private func moveOn(to index: Int) {
        leg = index
        position = .camera(Film.entryCamera(Film.places[index]))
    }

    /// Fades the photo of `index` out while the next flight is already moving.
    private func leave(_ index: Int) {
        withAnimation(.easeIn(duration: 0.3)) { titled[index] = false }
        withAnimation(.easeInOut(duration: 0.5)) { shown[index] = false }
    }

    private func play() async {
        // The tiles load under the cover (a fixed 2.5 s here, see the station above), for the rest under the photo.
        try? await Task.sleep(for: .seconds(2.5))
        let zero = ContinuousClock.now
        let begin = startLeg == 2 ? 26.4 : 0
        func at(_ seconds: Double) async {
            try? await Task.sleep(until: zero.advanced(by: .seconds(seconds - begin)), clock: .continuous)
        }
        if startLeg < 2 {
            await playToPragserWildsee(at)
        }
        // Drei Zinnen.
        await at(26.4)
        fly(2)
        leave(1)
        await at(32.4)
        dive(2)
        await at(33.6)
        withAnimation(.easeOut(duration: 0.8)) { titled[2] = true }
        // The end: up until the whole trip is seen, then the numbers and the buttons.
        await at(35.3)
        leg = 3
        await at(35.4)
        fly(3)
        withAnimation(.easeOut(duration: 0.3)) { titled[2] = false }
        withAnimation(.easeInOut(duration: 0.6)) { shown[2] = false }
        await at(40.9)
        withAnimation(.easeOut(duration: 0.8)) { showsEnd = true }
        StationProofTests.mark("end card", name)
    }

    /// From home to the photo of the Pragser Wildsee (0 to 26.4 s).
    private func playToPragserWildsee(_ at: (Double) async -> Void) async {
        fly(0)
        withAnimation(.easeOut(duration: 0.35)) { coverOpacity = 0 }
        await at(0.2)
        withAnimation(.easeOut(duration: 0.5)) { showsDate = true }
        await at(2.7)
        withAnimation(.easeIn(duration: 0.4)) { showsDate = false }
        await at(3.0)
        withAnimation(.easeOut(duration: 0.5)) { showsCaption = true }
        await at(5.9)
        withAnimation(.easeIn(duration: 0.4)) { showsCaption = false }
        // Seceda: the intro's 6.4 s and 8.0 s of approach.
        await at(14.4)
        dive(0)
        await at(15.0)
        moveOn(to: 1)
        await at(15.6)
        withAnimation(.easeOut(duration: 0.8)) { titled[0] = true }
        // Pragser Wildsee: 6.0 s of approach.
        await at(17.4)
        fly(1)
        leave(0)
        await at(23.4)
        dive(1)
        await at(24.0)
        moveOn(to: 2)
        await at(24.6)
        withAnimation(.easeOut(duration: 0.8)) { titled[1] = true }
    }
}

@MainActor
final class StationProofTests: XCTestCase {
    /// The film's runs, each after a black slate; the workflow records the simulator's screen and cuts at the slates.
    /// (The station alone: `StationProofView`.) The first recording of the whole film (7733f8f6, run 46798125489)
    /// lost the simulator's picture after 28 s, at the photo of the Pragser Wildsee, although the test and Apple's
    /// camera ran on to the end; so this one records only the rest from that photo on, twice (the first run loads
    /// the map's tiles), and logs the app's state each second and every change of it.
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
            let view = FilmProofView(name: run.name, photos: photos, fromLeg: run.fromLeg)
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
