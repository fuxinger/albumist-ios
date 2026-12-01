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
}

enum StationProofVersion: String {
    case apple, own

    /// How long the test shows it: hold, flight, dive and the photo.
    var seconds: Double { self == .apple ? 17 : 16 }
}

private struct StationProofView: View {
    let version: StationProofVersion
    let photo: UIImage
    let controller: GlobeController
    let metrics: PrototypeMetrics

    @State private var flight = 0
    @State private var showsTitle = false
    @State private var showsDot = false
    @State private var dives = false
    @State private var pushesIn = false

    var body: some View {
        ZStack {
            if version == .apple { appleMap } else { ownGlobe }
            dot
            photoLayer
            title
        }
        .ignoresSafeArea()
        .background(Color.black)
        .task { await play() }
    }

    private var appleMap: some View {
        Map(initialPosition: .camera(MapCamera(centerCoordinate: ProofStation.standpoint, distance: 2_400_000,
                                               heading: 0, pitch: 0))) {
            MapPolyline(coordinates: ProofStation.route)
                .stroke(ProofStation.warm, lineWidth: 5)
        }
        .mapStyle(.imagery(elevation: .realistic))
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
            .scaleEffect(pushesIn ? 1.06 : (dives ? 1.0 : (version == .own ? 1.3 : 1.08)))
            .clipped()
        if version == .apple {
            picture.opacity(dives ? 1 : 0)
        } else {
            picture.mask { Circle().scale(dives ? 2.4 : 0.001) }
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
        try? await Task.sleep(for: .seconds(2))
        withAnimation(.easeOut(duration: 0.8)) { showsTitle = true }
        if version == .apple {
            StationProofTests.mark("flight", version)
            flight += 1
            try? await Task.sleep(for: .seconds(8.7))
            StationProofTests.mark("dive", version)
            withAnimation(.easeInOut(duration: 1.4)) { dives = true }
        } else {
            StationProofTests.mark("flight", version)
            controller.fly(to: GlobeCamera(center: GeoCoordinate(latitude: 46.6008, longitude: 11.7235),
                                           widthMeters: 3_200_000), duration: 6.5)
            try? await Task.sleep(for: .seconds(6.6))
            withAnimation(.easeOut(duration: 0.6)) { showsDot = true }
            try? await Task.sleep(for: .seconds(0.9))
            StationProofTests.mark("dive", version)
            withAnimation(.easeInOut(duration: 1.6)) { dives = true }
        }
        try? await Task.sleep(for: .seconds(1.6))
        withAnimation(.linear(duration: 4)) { pushesIn = true }
    }
}

@MainActor
final class StationProofTests: XCTestCase {
    /// Apple's map twice (the first flight loads the tiles), then our own globe; the workflow
    /// records the simulator's screen and cuts the parts by these marks.
    func testOneStationInBothVersions() async throws {
        let photo = try XCTUnwrap(Self.photo(), "The photo next to this file could not be read")
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.overrideUserInterfaceStyle = .dark
        for (run, version) in [StationProofVersion.apple, .apple, .own].enumerated() {
            let view = StationProofView(version: version, photo: photo, controller: GlobeController(camera: .wholeEarth),
                                        metrics: PrototypeMetrics())
            window.rootViewController = UIHostingController(rootView: view)
            window.makeKeyAndVisible()
            Self.mark("start run=\(run)", version)
            try await Task.sleep(for: .seconds(version.seconds))
            Self.mark("end run=\(run)", version)
        }
        window.isHidden = true
    }

    static func mark(_ what: String, _ version: StationProofVersion) {
        let milliseconds = Int((Date().timeIntervalSince1970 * 1000).rounded())
        print("STATION_PROOF \(what) version=\(version.rawValue) unix_ms=\(milliseconds)")
    }

    private static func photo() -> UIImage? {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        if let image = UIImage(contentsOfFile: here.appendingPathComponent("seceda-2518.jpg").path) { return image }
        let bundled = Bundle(for: StationProofTests.self).url(forResource: "seceda-2518", withExtension: "jpg")
        return bundled.flatMap { UIImage(contentsOfFile: $0.path) }
    }
}
