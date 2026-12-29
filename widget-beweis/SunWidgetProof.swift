#if ALBUMIST_OWNER
import AlbumistCore
import AlbumistMap
import AlbumistSunWidget
import EventKit
import Photos
import UIKit
import WidgetKit
import XCTest
@testable import Albumist

/// Throwaway (A254, Mac proof): makes the widget's pictures out of two free photos in the simulator's library and Albumist's own landscapes, by
/// the app's own way and into the shared folder, so that the widgets on the Home Screen show them. Never in main.
@MainActor
final class SunWidgetProof: XCTestCase {
    private let clock = ContinuousClock()

    private func say(_ text: String) { print("PROOF " + text) }

    private func memory() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return Int(info.phys_footprint) / 1_048_576
    }

    func testTwoPhotosAndTheLandscapesBecomeAPlan() async throws {
        let folder = try XCTUnwrap(SunWidgetFolder.shared, "the app has no right to the shared folder")
        let scale = Double(UITraitCollection.current.displayScale), now = Date.now, calendar = Calendar.autoupdatingCurrent
        say("folder is there; scale \(scale); zone \(TimeZone.current.identifier)")
        say("photo access \(PHPhotoLibrary.authorizationStatus(for: .readWrite).rawValue)")
        try? folder.clear()
        let drawing = try XCTUnwrap(SunWidgetDrawing(folder: folder, scale: scale), "the moon's picture")

        // The photos of the proof are those 2400 pixels wide; the simulator brings some of its own.
        var photos: [PHAsset] = []
        PHAsset.fetchAssets(with: .image, options: nil).enumerateObjects { asset, _, _ in
            if asset.pixelWidth == 2_400 { photos.append(asset) }
        }
        photos.sort { $0.pixelHeight > $1.pixelHeight }
        say("photos: \(photos.map { "\($0.pixelWidth)x\($0.pixelHeight)" })")
        XCTAssertEqual(photos.count, 2)

        var scenes: [SunWidgetSize: [SunWidgetPlan.Scene]] = [:]
        func make(_ source: SunWidgetSupply.Source, _ size: SunWidgetSize, _ trip: SunWidgetPlan.Trip?, _ name: String) async {
            let start = clock.now, before = memory()
            let outcome = await drawing.make(source, size, night: now, trip: trip)
            let time = (clock.now - start) / .seconds(1)
            if case .made(let scene) = outcome {
                scenes[size, default: []].append(scene)
                say(String(format: "made %@ %@ in %.2f s, memory %d to %d MB", name, size.rawValue, time, before, memory()))
            } else {
                say("NOT made \(name) \(size.rawValue): \(outcome)")
                XCTFail("\(name) \(size.rawValue): \(outcome)")
            }
        }
        for (number, size) in [SunWidgetSize.large, .medium].enumerated() where number < photos.count {
            let title = number == 0 ? "Toskana" : "Kopenhagen"
            let trip = SunWidgetPlan.Trip(id: "trip-proof-\(number)", firstDay: 9_000, title: title, month: now - 86_400 * 400)
            let photo = SunWidgetChoice.Candidate(photo: AssetID(photos[number].localIdentifier), trip: AlbumistID(trip.id), day: 9_000, rank: 1)
            await make(.photo(photo), size, trip, trip.title)
        }
        for landscape in SunWidgetDrawing.landscapes { await make(.landscape(landscape), .small, nil, landscape) }

        // The sun of the morning, with the longest way down; the moon seven minutes from now.
        let greenwich = GeoCoordinate(latitude: 51.48, longitude: 0), night = now + 420
        var days = (0..<3).compactMap { calendar.date(byAdding: .day, value: $0, to: now) }.map {
            SunWidgetDay(holding: $0, home: greenwich, calendar: calendar).plan
        }
        days[0].steps = [.init(starts: days[0].starts, picture: 2), .init(starts: night, picture: 0)]
        let reads = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        say("calendar: \(reads ? "may be read" : "status \(EKEventStore.authorizationStatus(for: .event).rawValue)")")
        if reads { try appoint(at: now + 7_200) }
        let plan = SunWidgetPlan(days: days, scenes: scenes, firstDay: calendar.startOfDay(for: now), showsAppointments: reads, isGerman: true)
        try folder.put(plan)
        XCTAssertEqual(folder.readPlan(), plan)
        say("plan written, \(folder.bytes / 1_024) KB in \(scenes.values.joined().count) scenes")
        try String(Int(night.timeIntervalSince1970)).write(toFile: "/tmp/probe/nacht.txt", atomically: true, encoding: .utf8)
        WidgetCenter.shared.reloadTimelines(ofKind: SunWidgetLink.kind)
    }

    private func appoint(at start: Date) throws {
        let store = EKEventStore(), event = EKEvent(eventStore: store)
        event.title = "Probetermin"
        event.startDate = start
        event.endDate = start + 3_600
        event.calendar = store.defaultCalendarForNewEvents
        do {
            try store.save(event, span: .thisEvent)
            say("appointment saved")
        } catch { say("no appointment: \(error.localizedDescription)") }
    }
}
#endif
