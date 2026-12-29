#if ALBUMIST_OWNER
import AlbumistCore
import AlbumistEngine
import AlbumistMap
import AlbumistSunWidget
import EventKit
import SwiftUI
import UIKit
import WidgetKit

/// Prepares the pictures of the sun widget for the next days (A254, E30-203), in the folder both programs share: the widget itself has too
/// little memory and time for it. First only in Fuchs' own builds (`.github/hidden-switches.json`).
@MainActor @Observable
final class SunWidgetMaker {
    static let shared = SunWidgetMaker()

    /// Whether the widget may name the next appointment: a switch in the settings, beside iOS's own question.
    private(set) var showsAppointments: Bool
    /// The switch is on, and iOS does not let Albumist read the calendar.
    private(set) var isDenied = false

    @ObservationIgnored private let folder: SunWidgetFolder?
    private static let key = "sunWidget.appointments"

    /// The sizes in use are prepared for so many days; the sun's times for longer, as after them the photos come again.
    private nonisolated static let ahead = 7, sunDays = 60

    private init() {
        folder = UITestSupport.isRunning || Purchases.hostsUnitTests ? nil : .shared
        showsAppointments = UserDefaults.standard.bool(forKey: Self.key)
    }

    /// Without the right to the shared folder there is no widget to prepare for.
    var isOffered: Bool { folder != nil }

    // MARK: The next days

    private struct OrderedTrip: Sendable {
        var plan: SunWidgetPlan.Trip
        var photos: Set<AssetID>
    }

    private struct Order: Sendable {
        var trips: [OrderedTrip]
        var facts: [AssetFacts]
        var home: GeoCoordinate?
        var inUse: Set<SunWidgetSize>
        var showsAppointments: Bool
        var isGerman: Bool
        var scale: Double

        /// The same day, trips and wishes: nothing to do.
        func mark(_ today: Int) -> String {
            let trips = trips.map { "\($0.plan.id) \($0.plan.firstDay) \($0.plan.title) \($0.photos.count)" }.sorted().joined(separator: "|")
            let home = home.map { "\($0.latitude) \($0.longitude)" } ?? "", sizes = inUse.map(\.rawValue).sorted().joined(separator: " ")
            return "\(today) \(StableHash.hex("\(trips)/\(home)/\(sizes)/\(showsAppointments)/\(isGerman)/\(TimeZone.current.identifier)"))"
        }
    }

    /// Called whenever the trips, the day or a choice changed while the app is on screen (`SunWidgetKeeper`).
    func keep(_ model: AppModel) async {
        guard let folder, let pipeline = model.pipeline, model.knowsTrips else { return }
        let inUse = await Self.sizesInUse(), travel = model.startTravelKey
        await model.travel.load(model, for: travel)
        guard !Task.isCancelled else { return }
        // A trip without a film would end in „Kein Film zu dieser Reise“. Where nobody knows yet, all may come.
        let films = model.travel.films(for: travel)
        let trips = model.proposals.compactMap { trip -> OrderedTrip? in
            guard trip.kind.area == .trips, films?.contains(trip.id) ?? true, let days = model.days(of: trip), model.mayRemind(of: trip, days: days)
            else { return nil }
            return OrderedTrip(plan: .init(id: trip.id.rawValue, firstDay: days.lowerBound, title: model.name(of: trip), month: .distantPast),
                               photos: model.photos(of: trip))
        }
        let order = Order(trips: trips, facts: model.facts, home: MapSummary.exactHome(settings: model.homeSettings, detected: model.detectedHome, now: .now),
                          inUse: inUse, showsAppointments: showsAppointments,
                          isGerman: Bundle.main.preferredLocalizations.first?.hasPrefix("de") ?? true, scale: UITraitCollection.current.displayScale)
        let work = Task.detached(priority: .utility) { await Self.work(order, in: folder, pipeline) }
        await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }

    private nonisolated static func work(_ order: Order, in folder: SunWidgetFolder, _ pipeline: AnalysisPipeline) async {
        let calendar = Calendar.autoupdatingCurrent, now = Date.now, zone = TimeZone.autoupdatingCurrent
        let today = LocalTime.day(LocalTime.wallClock(now, in: zone)), mark = order.mark(today), old = folder.readPlan()
        let notes = folder.readNotes(), trips = Dictionary(order.trips.map { ($0.plan.id, $0) }, uniquingKeysWith: { first, _ in first })
        var inSight = Set<String>()
        let shown = Set((old?.scenes.values.flatMap { $0 } ?? []).filter { $0.trip != nil }.map(\.source))
        for photo in shown where await ThumbnailCache.shared.isInSight(AssetID(photo)) { inSight.insert(photo) }
        guard old == nil || notes.done != mark || inSight != shown else { return }
        guard let drawing = SunWidgetDrawing(folder: folder, scale: order.scale),
              let candidates = try? await pipeline.sunWidgetCandidates(
                SunWidgetPhotos(of: order.trips.map { .init(id: AlbumistID($0.plan.id), photos: $0.photos) }, in: order.facts, zone: zone)) else { return }
        var supply = SunWidgetSupply(from: old, at: now, today: today, inUse: order.inUse, ahead: ahead, choice: SunWidgetChoice(candidates),
                                     landscapes: SunWidgetDrawing.landscapes, notes: notes, calendar: calendar) { scene in
            guard let id = scene.trip?.id, let trip = trips[id], inSight.contains(scene.source), trip.photos.contains(AssetID(scene.source)) else { return nil }
            return trip.plan
        }
        let days = (0..<sunDays).compactMap { calendar.date(byAdding: .day, value: $0, to: now) }.map {
            SunWidgetDay(holding: $0, home: order.home, calendar: calendar).plan
        }
        var written = old
        func write(_ supply: SunWidgetSupply) async {
            let plan = SunWidgetPlan(days: days, scenes: supply.scenes, firstDay: calendar.startOfDay(for: now), showsAppointments: order.showsAppointments,
                                     isGerman: order.isGerman)
            guard plan != written, (try? folder.put(plan)) != nil else { return }
            written = plan
            WidgetCenter.shared.reloadTimelines(ofKind: SunWidgetLink.kind)
        }
        let clock = ContinuousClock()
        var seconds: [Double] = []
        let isDone = await supply.fill { source, size, day in
            let start = clock.now, night = (calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: now)) ?? now) + 21 * 3_600
            var trip: SunWidgetPlan.Trip?
            if case .photo(let photo) = source {
                trip = trips[photo.trip.rawValue]?.plan
                // The middle of the photo's day: its month is what counts.
                trip?.month = Date(timeIntervalSinceReferenceDate: Double(photo.day) * 86_400 + 43_200)
            }
            let outcome = await drawing.make(source, size, night: night, trip: trip)
            if case .made = outcome { seconds.append((clock.now - start) / .seconds(1)) }
            return outcome
        } isUsable: { await write($0) }
        var after = supply.notes
        for time in seconds { after.took(time) }
        after.done = isDone ? mark : nil
        // Stopped halfway: what is made shows, and the next opening goes on.
        if !isDone { await write(supply) }
        folder.write(after)
    }

    private nonisolated static func sizesInUse() async -> Set<SunWidgetSize> {
        await withCheckedContinuation { continuation in
            WidgetCenter.shared.getCurrentConfigurations { result in
                let widgets = (try? result.get()) ?? []
                continuation.resume(returning: Set(widgets.filter { $0.kind == SunWidgetLink.kind }.map { SunWidgetSize($0.family) }))
            }
        }
    }

    // MARK: Taking it back

    /// "Analyse neu aufbauen", and photo access taken away: nothing made from photos stays behind.
    func forget() async {
        guard let folder else { return }
        await Task.detached(priority: .userInitiated) { try? folder.clear() }.value
        WidgetCenter.shared.reloadTimelines(ofKind: SunWidgetLink.kind)
    }

    // MARK: The appointments

    /// iOS asks the first time; without its yes the switch goes back.
    func showAppointments(_ isOn: Bool) async {
        isDenied = false
        if isOn {
            let isAllowed = (try? await EKEventStore().requestFullAccessToEvents()) ?? false
            guard isAllowed else { return isDenied = true }
        }
        showsAppointments = isOn
        UserDefaults.standard.set(isOn, forKey: Self.key)
    }

    // MARK: The report

    /// Numbers only: what is prepared, and what the widget says of itself.
    func lines() async -> [String] {
        guard let folder else { return ["sun widget: no shared folder"] }
        return await Task.detached(priority: .userInitiated) {
            let plan = folder.readPlan(), calendar = Calendar.autoupdatingCurrent
            let days = SunWidgetSize.allCases.compactMap { size in
                plan.map { (size, $0.ahead(size, from: .now, days: Self.ahead, calendar: calendar) { _ in true }.count { $0 != nil }) }
            }
            return [(folder.readRecord() ?? SunWidgetRecord()).line,
                    folder.readNotes().line(days: Dictionary(uniqueKeysWithValues: days), bytes: folder.bytes)]
        }.value
    }
}

/// On the app's window: the widget's pictures are looked at whenever the trips, the day or a choice changed, and the sunken sun leads to its film.
struct SunWidgetKeeper: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var maker = SunWidgetMaker.shared

    private struct Wanted: Equatable {
        var isOpen: Bool
        var isWithoutPhotos: Bool
        var suggestions: Date?
        var choices: Int
        var day: Int
        var showsAppointments: Bool
        var home: StartTravel.Homes
    }

    func body(content: Content) -> some View {
        let wanted = Wanted(isOpen: scenePhase == .active && model.phase == .ready && !model.analysis.isRunning, isWithoutPhotos: model.phase == .noAccess,
                            suggestions: model.snapshot?.generatedAt, choices: model.choicesMade,
                            day: LocalTime.day(LocalTime.wallClock(.now, in: .current)), showsAppointments: maker.showsAppointments, home: model.homes)
        content
            .task(id: wanted) {
                guard maker.isOffered else { return }
                if wanted.isWithoutPhotos { return await maker.forget() }
                guard wanted.isOpen else { return }
                // After what the page does first, and once for several changes in a row.
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                await maker.keep(model)
            }
            .onOpenURL { url in
                guard let film = SunWidgetLink.film(url) else { return }
                model.arrival = .film(TripReminderTarget(trip: AlbumistID(film.trip), firstDay: film.firstDay))
            }
    }
}

/// The settings' row for the widget. Its words are German and stand here, not in the catalog of the app's texts, until the widget is for everybody.
struct SunWidgetSection: View {
    @State private var maker = SunWidgetMaker.shared

    var body: some View {
        if maker.isOffered {
            Section {
                Toggle(isOn: Binding { maker.showsAppointments } set: { isOn in Task { await maker.showAppointments(isOn) } }) {
                    Label { Text(verbatim: "Nächster Termin im Widget") } icon: { Image(systemName: "sun.horizon") }.symbolAboveRowWords()
                }
                .accessibilityIdentifier("settings.sunWidget")
                if maker.isDenied, let settings = URL(string: UIApplication.openSettingsURLString) {
                    Link(destination: settings) { Text(verbatim: "Kalender in den iPhone-Einstellungen erlauben") }
                }
            } footer: {
                Text(verbatim: "Das Widget „Sonne“ liest deine Termine nur auf dem iPhone und speichert keinen. So kommt es auf den Home-Bildschirm: "
                     + "lange auf eine freie Stelle drücken, „Bearbeiten“, „Widget hinzufügen“, „Albumist“.")
            }
        }
    }
}
#endif
