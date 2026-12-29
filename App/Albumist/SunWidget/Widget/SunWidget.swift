#if ALBUMIST_OWNER
import AlbumistSunWidget
import AppIntents
import SwiftUI
import WidgetKit

/// The sun widget (A254, E30-203): the sun carries the date over a photo of a trip, wanders over the day and sets at a tap; the next one plays
/// the trip's film. A program of its own inside the app. It shows what Albumist prepared (`SunWidgetMaker`, `SunWidgetFolder`), reads the
/// iPhone's calendar if its user wants it, and sends nothing anywhere.
@main
struct AlbumistWidgets: WidgetBundle {
    var body: some Widget { SunWidget() }
}

struct SunWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SunWidgetLink.kind, provider: SunTimeline()) { SunWidgetView(entry: $0) }
            .configurationDisplayName(Text(verbatim: "Sonne"))
            .description(Text(verbatim: "Die Sonne trägt dein Datum und wandert über deine Reisefotos."))
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
            // A photo stays on the iPhone: not on the Mac either, where iOS shows an iPhone's widgets as well.
            .disfavoredLocations([.iPhoneWidgetsOnMac], for: [.systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}

/// A tap on the sun: it runs in the widget's own process, and iOS then loads the widgets anew.
struct SunSetsIntent: AppIntent {
    static let title: LocalizedStringResource = "Albumist"
    static let isDiscoverable = false

    @Parameter(title: "Albumist") var size: String

    init() {}
    init(size: SunWidgetSize) { self.size = size.rawValue }

    func perform() async throws -> some IntentResult {
        let now = Date.now
        if let size = SunWidgetSize(rawValue: size) { SunWidgetStore.change { $0.tapped(size, at: now) } }
        return .result()
    }
}

/// The button around it: here, as no file that knows App Intents may hold a picture (`TripVoiceSourceTests`).
struct SunSets<Label: View>: View {
    let size: SunWidgetSize
    @ViewBuilder let label: Label

    var body: some View {
        Button(intent: SunSetsIntent(size: size)) { label }.buttonStyle(ClearButtonStyle())
    }
}

struct ClearButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

struct SunEntry: TimelineEntry {
    var now: SunWidgetTimeline.Entry
    var size: SunWidgetSize
    var words: SunWidgetWords
    /// The widget's size on this iPhone.
    var room: CGSize

    var date: Date { now.date }
}

struct SunTimeline: TimelineProvider {
    func placeholder(in context: Context) -> SunEntry { Self.entries(context.family, room: context.displaySize, countsAsLoad: false).entries[0] }

    /// Also the picture in the gallery, where the calendar has no business yet.
    func getSnapshot(in context: Context, completion: @escaping (SunEntry) -> Void) { completion(placeholder(in: context)) }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SunEntry>) -> Void) {
        let answer = Self.entries(context.family, room: context.displaySize, countsAsLoad: true)
        completion(Timeline(entries: answer.entries, policy: .after(answer.again)))
    }

    private static func entries(_ family: WidgetFamily, room: CGSize, countsAsLoad: Bool) -> (entries: [SunEntry], again: Date) {
        let size = SunWidgetSize(family), now = Date.now, calendar = Calendar.autoupdatingCurrent, plan = SunWidgetStore.folder?.readPlan()
        let asks = plan?.showsAppointments == true && size != .small && countsAsLoad
        let events = asks ? SunWidgetCalendar.events(from: now, calendar: calendar) : nil
        let record = countsAsLoad
            ? SunWidgetStore.change { $0.loading(size, isPrepared: plan != nil, readsCalendar: asks ? events != nil : nil, memory: SunWidgetStore.memory()) }
            : SunWidgetRecord()
        let answer = SunWidgetTimeline.answer(at: now, size: size, plan: plan, sunk: record.sunk(size), events: events ?? [], calendar: calendar)
        let words = SunWidgetWords(isGerman: plan?.isGerman ?? (Locale.preferredLanguages.first?.hasPrefix("de") == true))
        return (answer.entries.map { SunEntry(now: $0, size: size, words: words, room: room) }, answer.again)
    }
}
#endif
