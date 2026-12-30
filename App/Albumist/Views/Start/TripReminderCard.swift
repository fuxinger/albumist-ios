import SwiftUI
import UIKit
import AlbumistCore

/// The one question about the reminders on the start page (A158, E30-126; when: `TripReminderQuestion`), the last of what stands first there.
/// Its own view, so what it reads of the trips redraws only this.
struct TripReminderSlot: View {
    /// Something else on the page needs the user first.
    var isBusy: Bool
    @Environment(AppModel.self) private var model
    @State private var notifications = FinishNotificationAsk.shared

    var body: some View {
        if let card = model.reminderCard(permission: notifications.permission, isBusy: isBusy) {
            TripReminderCard(card: card)
        }
    }
}

struct TripReminderCard: View {
    var card: AppModel.ReminderCard

    var body: some View {
        Card {
            switch card {
            case .question, .answered(.asking):
                TripReminderQuestionView(asking: card != .question)
            case .answered(.promised):
                TripReminderNote(symbol: "bell.badge", title: Text("Albumist erinnert dich an deine Reisen."),
                                 text: Text("Ausschalten kannst du es jederzeit in den Einstellungen."))
            case .answered(.denied):
                TripReminderNote(symbol: "bell.slash", title: Text("Mitteilungen sind für Albumist ausgeschaltet"), text: nil)
                Button("In den iPhone-Einstellungen erlauben") { TripReminderSettingsLink.open() }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("reminders.openSettings")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reminders.card")
    }
}

private struct TripReminderQuestionView: View {
    /// "Ja, erinnern" was tapped, and iOS asks now.
    var asking: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        TripReminderNote(symbol: "bell", title: Text("Soll Albumist dich an deine Reisen erinnern?"),
                         text: Text("""
                             Mit einer Mitteilung, wenn eine Reise fertig ist und wenn sie ein Jahr oder länger her ist. Höchstens eine pro Woche. \
                             Auf dem Sperrbildschirm steht nie, wo du warst.
                             """))
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.s) { answers }
                .environment(\.sideBySideButtons, true)
            VStack(spacing: Theme.Spacing.s) { answers }
        }
        .disabled(asking)
    }

    @ViewBuilder private var answers: some View {
        Button("Ja, erinnern") { Task { await model.answerReminders(true) } }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("reminders.yes")
        Button("Nein, danke") { Task { await model.answerReminders(false) } }
            .buttonStyle(SecondaryButtonStyle())
            .accessibilityIdentifier("reminders.no")
    }
}

/// The bell beside the words; at the accessibility text sizes above them.
private struct TripReminderNote: View {
    var symbol: String
    var title: Text
    var text: Text?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Spacing.m))
        layout {
            IconTile(systemName: symbol, tint: Theme.accent)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                title
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                text
                    .font(.subheadline)
                    .foregroundStyle(.noteText)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Albumist's notifications in the iPhone's settings.
@MainActor
enum TripReminderSettingsLink {
    static func open() {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
    }
}

/// "Mitteilungen" in the settings: the switch of the reminders, and the way out when iOS allows Albumist no notifications.
struct TripReminderSection: View {
    @Environment(AppModel.self) private var model
    @State private var notifications = FinishNotificationAsk.shared

    var body: some View {
        let isDenied = notifications.permission == .denied
        Section {
            Toggle("An deine Reisen erinnern", isOn: Binding(get: { isOn }, set: { turn(on: $0) }))
                .disabled(isDenied)
                .accessibilityIdentifier("settings.tripReminders")
                .task { await notifications.refresh() }
            if isDenied {
                Button("In den iPhone-Einstellungen erlauben") {
                    // Back with the permission, the reminders are on: that is what the way there was for.
                    model.settings.reminders.isOn = true
                    TripReminderSettingsLink.open()
                }
                .accessibilityIdentifier("settings.tripReminders.allow")
            }
        } header: {
            Text("Mitteilungen")
        } footer: {
            if isDenied {
                Text("Mitteilungen sind für Albumist gerade ausgeschaltet.")
            } else {
                Text("Nach einer Reise und am Jahrestag, höchstens eine pro Woche, nie mit dem Ort der Reise.")
            }
        }
    }

    /// On only where a reminder comes: after a "yes" on another iPhone this one's iOS was not asked yet.
    private var isOn: Bool {
        guard model.settings.reminders.isOn == true else { return false }
        return notifications.permission.map { $0 == .allowed } ?? true
    }

    private func turn(on isOn: Bool) {
        model.settings.reminders.isOn = isOn
        guard isOn, notifications.permission != .allowed else { return }
        Task { await notifications.ask(forFinish: false) }
    }
}

/// Keeps iOS's reminders as the trips and the user's choices have them, while Albumist is open (`AppModel.keepReminders`).
struct TripReminderKeeper: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var notifications = FinishNotificationAsk.shared

    /// Whatever of these changes, the reminders are looked at again.
    private struct Wanted: Equatable {
        var input: TripReminderUpkeep.Input
        var reminders: ReminderSettings
        var suggestions: Date?
        var choices: Int
        var day: Int
        var isOpen: Bool
    }

    func body(content: Content) -> some View {
        let input = TripReminderUpkeep.Input(isOn: model.settings.reminders.isOn, permission: notifications.permission,
                                             hasPhotoAccess: model.access.canRead, knowsTrips: model.knowsTrips)
        // Not before the settings are read: until then nobody knows whether they are wanted.
        let isOpen = Self.isAllowed && scenePhase == .active && (model.phase == .ready || model.phase == .noAccess)
        let wanted = Wanted(input: input, reminders: model.settings.reminders, suggestions: model.snapshot?.generatedAt, choices: model.choicesMade,
                            day: LocalTime.day(LocalTime.wallClock(.now, in: .current)), isOpen: isOpen)
        content
            .task(id: wanted) {
                guard isOpen else { return }
                // After what the page does first, and once for several changes in a row; a "no" at once.
                if TripReminderUpkeep.step(input) == .plan { try? await Task.sleep(for: .seconds(2)) }
                guard !Task.isCancelled else { return }
                await model.keepReminders(input)
            }
            .task(id: scenePhase) {
                guard Self.isAllowed, scenePhase == .active else { return }
                await TripReminderNotifications.removeShown()
                // Allowed or taken away in the iPhone's settings meanwhile.
                await notifications.refresh()
            }
    }

    /// Not in the unit tests' host and in UI runs only where one asks for it: the simulator's list is no one's.
    static var isAllowed: Bool { UITestSupport.isRunning ? UITestSupport.asksTripReminders : !Purchases.hostsUnitTests }
}

/// "Nicht an diese Reise erinnern", "Wieder an diese Reise erinnern", in every menu of a trip.
struct TripReminderMenuButton: View {
    var choice: TripReminderChoice
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            switch choice {
            case .mute: Label("Nicht an diese Reise erinnern", systemImage: "bell.slash")
            case .unmute: Label("Wieder an diese Reise erinnern", systemImage: "bell")
            }
        }
    }
}

/// The long press on the start page's big photo, on the day it stands there for the trip's anniversary.
struct TripReminderPhotoMenu: ViewModifier {
    var hero: TravelHero
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        if case .anniversary = hero.reason {
            content
                .contentShape(.contextMenuPreview, Rectangle())
                .contextMenu {
                    TripReminderMenuButton(choice: .mute) {
                        if let trip = model.proposals.first(where: { $0.id == hero.trip }) { model.choose(.mute, for: trip) }
                    }
                    .accessibilityIdentifier("startPage.hero.remindNot")
                }
        } else {
            content
        }
    }
}
