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
    @ObservationIgnored private let turns = SunWidgetTurns()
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
        var ignored: Set<AssetID>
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
        // „Analyse neu aufbauen“ may have come meanwhile: then these trips are gone.
        guard !Task.isCancelled, model.knowsTrips else { return }
        // A trip without a film would end in „Kein Film zu dieser Reise“. Where nobody knows yet, all may come.
        let films = model.travel.films(for: travel)
        let trips = model.proposals.compactMap { trip -> OrderedTrip? in
            guard trip.kind.area == .trips, films?.contains(trip.id) ?? true, let days = model.days(of: trip), model.mayRemind(of: trip, days: days)
            else { return nil }
            return OrderedTrip(plan: .init(id: trip.id.rawValue, firstDay: days.lowerBound, title: model.name(of: trip), month: .distantPast),
                               photos: model.photos(of: trip))
        }
        let order = Order(trips: trips, ignored: model.ignoredIDs, facts: model.facts,
                          home: MapSummary.exactHome(settings: model.homeSettings, detected: model.detectedHome, now: .now),
                          inUse: inUse, showsAppointments: showsAppointments,
                          isGerman: Bundle.main.preferredLocalizations.first?.hasPrefix("de") ?? true, scale: UITraitCollection.current.displayScale)
        await turns.run(mayStop: true) { await Self.work(order, in: folder, pipeline) }
    }

    private nonisolated static func round(in folder: SunWidgetFolder) -> SunWidgetRound {
        SunWidgetRound(in: folder) { WidgetCenter.shared.reloadTimelines(ofKind: SunWidgetLink.kind) }
    }

    /// At once on every opening, also while an analysis runs, and to its end when Albumist is left right away: a photo that was deleted, hidden,
    /// ignored or taken out of its trip leaves the widget (BEFUNDE Z780). New pictures come later (`keep`).
    func tidy(_ model: AppModel) async {
        guard let folder else { return }
        let named = await Task.detached(priority: .userInitiated) { Set(folder.readPlan()?.scenes.values.joined().compactMap(\.trip?.id) ?? []) }.value
        guard !named.isEmpty else { return }
        // A trip nobody can name right now, as while the suggestions are made anew, keeps its photos until `keep` knows.
        var photos: [String: Set<AssetID>] = [:]
        for trip in model.knowsTrips ? model.proposals : [] where named.contains(trip.id.rawValue) {
            guard let days = model.days(of: trip) else { continue }
            photos[trip.id.rawValue] = model.mayRemind(of: trip, days: days) ? model.photos(of: trip) : []
        }
        let known = photos, ignored = model.ignoredIDs, isOn = showsAppointments
        await turns.run(mayStop: false) {
            var gone = Set<String>()
            for photo in folder.readPlan()?.photos ?? [] where await ThumbnailCache.shared.isKnownInSight(AssetID(photo)) == false { gone.insert(photo) }
            Self.round(in: folder).tidy(showsAppointments: isOn) { scene in
                guard let trip = scene.trip else { return true }
                let photo = AssetID(scene.source)
                return !gone.contains(scene.source) && !ignored.contains(photo) && known[trip.id]?.contains(photo) ?? true
            }
        }
    }

    private nonisolated static func work(_ order: Order, in folder: SunWidgetFolder, _ pipeline: AnalysisPipeline) async {
        guard !Task.isCancelled else { return }
        let calendar = Calendar.autoupdatingCurrent, now = Date.now, zone = TimeZone.autoupdatingCurrent, round = Self.round(in: folder)
        let today = LocalTime.day(LocalTime.wallClock(now, in: zone)), mark = order.mark(today), old = folder.readPlan(), notes = folder.readNotes()
        let known = order.trips.map { OrderedTrip(plan: $0.plan, photos: $0.photos.subtracting(order.ignored)) }
        let trips = Dictionary(known.map { ($0.plan.id, $0) }, uniquingKeysWith: { first, _ in first })
        let shown = old?.photos ?? []
        var inSight = Set<String>()
        for photo in shown {
            // No answer says nothing about the photo: the next opening asks again.
            guard let isInSight = await ThumbnailCache.shared.isKnownInSight(AssetID(photo)) else { return }
            if isInSight { inSight.insert(photo) }
        }
        guard inSight != shown || !round.isDone(old, notes, for: mark) else { return }
        guard let drawing = SunWidgetDrawing(folder: folder, scale: order.scale),
              let candidates = try? await pipeline.sunWidgetCandidates(
                SunWidgetPhotos(of: known.map { .init(id: AlbumistID($0.plan.id), photos: $0.photos) }, in: order.facts, zone: zone)),
              !Task.isCancelled else { return }
        let supply = SunWidgetSupply(from: old, at: now, today: today, inUse: order.inUse, ahead: ahead, choice: SunWidgetChoice(candidates),
                                     landscapes: SunWidgetDrawing.landscapes, notes: notes, calendar: calendar, isThere: folder.hasScene) { scene in
            guard let id = scene.trip?.id, let trip = trips[id], inSight.contains(scene.source), trip.photos.contains(AssetID(scene.source)) else { return nil }
            return trip.plan
        }
        let days = (0..<sunDays).compactMap { calendar.date(byAdding: .day, value: $0, to: now) }.map {
            SunWidgetDay(holding: $0, home: order.home, calendar: calendar).plan
        }
        await round.fill(supply, over: old, for: mark) { scenes in
            SunWidgetPlan(days: days, scenes: scenes, firstDay: calendar.startOfDay(for: now), showsAppointments: order.showsAppointments,
                          isGerman: order.isGerman)
        } make: { source, size, day in
            let night = (calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: now)) ?? now) + 21 * 3_600
            var trip: SunWidgetPlan.Trip?
            if case .photo(let photo) = source {
                trip = trips[photo.trip.rawValue]?.plan
                // The middle of the photo's day: its month is what counts.
                trip?.month = Date(timeIntervalSinceReferenceDate: Double(photo.day) * 86_400 + 43_200)
            }
            return await drawing.make(source, size, night: night, trip: trip)
        }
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

    /// "Analyse neu aufbauen", and photo access taken away: nothing made from photos stays behind. Pictures being made right now stop first, as
    /// they wrote their plan again otherwise (BEFUNDE Z779).
    func forget() async {
        guard let folder else { return }
        await turns.run(mayStop: false) {
            try? folder.clear()
            WidgetCenter.shared.reloadTimelines(ofKind: SunWidgetLink.kind)
        }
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
        // The widget follows at once, whatever else goes on (BEFUNDE Z780).
        guard let folder else { return }
        await turns.run(mayStop: false) { Self.round(in: folder).tidy(showsAppointments: isOn) { _ in true } }
    }

    /// Albumist is left: an appointment may have been made, moved or called off since the widget looked last (BEFUNDE Z782).
    func isLeft() {
        guard isOffered, showsAppointments else { return }
        WidgetCenter.shared.reloadTimelines(ofKind: SunWidgetLink.kind)
    }

    // MARK: The report

    /// Numbers only: what is prepared, and what the widget says of itself.
    func lines() async -> [String] {
        guard let folder else { return ["sun widget: no shared folder"] }
        return await Task.detached(priority: .userInitiated) {
            let plan = folder.readPlan(), calendar = Calendar.autoupdatingCurrent
            let days = SunWidgetSize.allCases.compactMap { size in
                plan.map { (size, $0.ahead(size, from: .now, days: Self.ahead, calendar: calendar).count { $0 != nil }) }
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
        var isAnalyzing: Bool
        var isWithoutPhotos: Bool
        var suggestions: Date?
        var choices: Int
        var ignored: Int
        var day: Int
        var showsAppointments: Bool
        var home: StartTravel.Homes
    }

    func body(content: Content) -> some View {
        let wanted = Wanted(isOpen: scenePhase == .active && model.phase == .ready, isAnalyzing: model.analysis.isRunning,
                            isWithoutPhotos: model.phase == .noAccess, suggestions: model.snapshot?.generatedAt, choices: model.choicesMade,
                            ignored: model.ignoredIDs.count,
                            day: LocalTime.day(LocalTime.wallClock(.now, in: .current)), showsAppointments: maker.showsAppointments, home: model.homes)
        content
            .task(id: wanted) {
                guard maker.isOffered else { return }
                if wanted.isWithoutPhotos { return await maker.forget() }
                guard wanted.isOpen else { return }
                await maker.tidy(model)
                guard !wanted.isAnalyzing else { return }
                // After what the page does first, and once for several changes in a row.
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                await maker.keep(model)
            }
            .onChange(of: scenePhase) { _, phase in if phase == .background { maker.isLeft() } }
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
