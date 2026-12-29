#if ALBUMIST_OWNER
import AppIntents
import SwiftUI
import WidgetKit

/// The movement test of the window widget (A213, E30-181): does the shade glide on Fuchs' iPhone, or does it jump as in the simulator?
/// Only in his own builds (`.github/hidden-switches.json`): the gate big refuses every build while these files are there. Two widgets, a free
/// sample photo, nothing of his library. It goes when the real widget comes (E30-178).
@main
struct MovementTestWidgets: WidgetBundle {
    var body: some Widget {
        WindowTestWidget()
        BarsTestWidget()
    }
}

struct WindowTestWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MovementTestWindow", provider: TapTimeline(side: .window)) { entry in
            Tappable(entry: entry, side: .window) { WindowTestView(entry: entry) }
        }
        .configurationDisplayName(Text(verbatim: "Fenster (Test)"))
        .description(Text(verbatim: "Ein Tipp öffnet das Rollo, der nächste schließt es."))
        .supportedFamilies([.systemLarge])
        .contentMarginsDisabled()
    }
}

struct BarsTestWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MovementTestBars", provider: TapTimeline(side: .bars)) { entry in
            Tappable(entry: entry, side: .bars) { BarsTestView(entry: entry) }
        }
        .configurationDisplayName(Text(verbatim: "Vier Balken (Test)"))
        .description(Text(verbatim: "Ein Tipp bewegt vier Balken auf vier Arten."))
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

/// A tap in one of the two widgets. It runs in the widgets' own process, and iOS then loads that widget anew.
struct MoveTestIntent: AppIntent {
    static let title: LocalizedStringResource = "Albumist"
    static let isDiscoverable = false

    @Parameter(title: "Albumist") var side: String
    @Parameter(title: "Albumist") var open: Bool

    init() {}

    init(side: WidgetTapRecord.Side, open: Bool) {
        self.side = side.rawValue
        self.open = open
    }

    func perform() async throws -> some IntentResult {
        let now = Date.now
        if let side = WidgetTapRecord.Side(rawValue: side) { WidgetTapStore.change { $0.tapped(side, open: open, at: now) } }
        return .result()
    }
}

struct TapEntry: TimelineEntry {
    let date: Date
    var isOpen = false
    var lines: [String] = []
    var isWarned = false
    /// The widget's size on this iPhone.
    var size: CGSize
}

struct TapTimeline: TimelineProvider {
    let side: WidgetTapRecord.Side

    func placeholder(in context: Context) -> TapEntry { TapEntry(date: .now, size: context.displaySize) }

    func getSnapshot(in context: Context, completion: @escaping (TapEntry) -> Void) { completion(placeholder(in: context)) }

    /// One picture that stays until the next tap: nothing here follows the clock.
    func getTimeline(in context: Context, completion: @escaping (Timeline<TapEntry>) -> Void) {
        let conditions = WidgetTapStore.conditions(), record = WidgetTapStore.change { $0.loading(side, memory: WidgetTapStore.memory()) }
        let entry = TapEntry(date: .now, isOpen: record[side].isOpen, lines: record.lines(conditions),
                             isWarned: WidgetTapRecord.warning(conditions) != nil, size: context.displaySize)
        completion(Timeline(entries: [entry], policy: .never))
    }
}

/// The picture lies free, and a clear button over all of it takes the tap: pictures inside a toggle turned grey (Mac trial 52217863028).
struct Tappable<Content: View>: View {
    let entry: TapEntry
    let side: WidgetTapRecord.Side
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            content
            Button(intent: MoveTestIntent(side: side, open: !entry.isOpen)) { Color.white.opacity(0.001) }
                .buttonStyle(QuietButtonStyle())
                .accessibilityLabel(Text(verbatim: entry.isOpen ? "Schließen" : "Öffnen"))
        }
        .containerBackground(for: .widget) { Color(red: 0.5, green: 0.49, blue: 0.47) }
    }
}

struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.contentShape(Rectangle()) }
}
#endif
