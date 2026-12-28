import Foundation
import AlbumistCore

/// The words of the self-check in the settings (A157), in one place so the row and the page say the same.
enum SelfCheckText {
    /// The value of the settings row.
    static func value(_ summary: SelfCheckSummary) -> String {
        switch summary.state {
        case .notChecked: String(localized: "Noch nicht geprüft")
        case .fine: String(localized: "Alles in Ordnung")
        case .fineSoFar: String(localized: "Bisher in Ordnung")
        case .hints(let count): hints(count)
        case .fault: String(localized: "Fehler in Albumist")
        }
    }

    static func hints(_ count: Int) -> String { String(localized: "\(count) \(count.formatted()) Hinweise") }

    /// The page's headline: the row's words, a fault as a sentence.
    static func headline(_ summary: SelfCheckSummary) -> String {
        summary.state == .fault ? String(localized: "Albumist hat einen Fehler gemacht") : value(summary)
    }

    /// The line below the headline.
    static func detail(_ summary: SelfCheckSummary) -> String? {
        switch summary.state {
        case .notChecked: String(localized: "Nach der nächsten vollständigen Analyse prüft Albumist sich von allein.")
        case .hints: summary.trips.isEmpty ? String(localized: "Schau dir diese Fotos kurz an.")
            : String(localized: "Schau dir diese Reisen kurz an. Vielleicht hat jemand anderes fotografiert.")
        case .fault: String(localized: "Deine Fotos sind unverändert. Du musst nichts tun.")
        case .fine, .fineSoFar: checked(summary)
        }
    }

    /// "Zuletzt geprüft vor 2 Stunden".
    static func checked(_ summary: SelfCheckSummary) -> String? {
        summary.checked.map { String(localized: "Zuletzt geprüft \($0.formatted(.relative(presentation: .named)))") }
    }

    static func title(_ topic: SelfCheckSummary.Topic) -> String {
        switch topic {
        case .noTripIsLost: String(localized: "Keine gefundene Reise geht verloren")
        case .noPhotoInTwoTrips: String(localized: "Kein Foto steckt in zwei Reisen")
        case .detailsFit: String(localized: "Zeitraum und Titelbild stimmen, kein Name ist doppelt")
        case .sameNumberEverywhere: String(localized: "Jede Zahl ist überall gleich")
        case .sameAgain: String(localized: "Eine zweite Analyse ergibt dasselbe")
        }
    }

    /// The five lines in one below the hints: „bisher“ as in the state of the page while a line has no tick.
    static func rest(_ summary: SelfCheckSummary) -> String {
        summary.everyLineHasItsTick ? String(localized: "Alles andere ist in Ordnung") : String(localized: "Alles andere ist bisher in Ordnung")
    }

    /// The sign in front of a line, for VoiceOver; nil where there is none.
    static func spoken(_ mark: SelfCheckSummary.Mark) -> String? {
        switch mark {
        case .fine: String(localized: "Geprüft")
        case .fault: String(localized: "Fehler")
        case .open, .doesNotApply: nil
        }
    }

    /// What stands below a line without a tick.
    static func note(_ topic: SelfCheckSummary.Topic, _ mark: SelfCheckSummary.Mark) -> String? {
        switch mark {
        case .fine: nil
        case .fault: fault(topic)
        case .open(atNight: true): String(localized: "Kommt nachts beim Laden dran")
        case .open(atNight: false): String(localized: "Kommt nach der nächsten vollständigen Analyse dran")
        case .doesNotApply(.tripsOff): String(localized: "Der Bereich Reisen war ausgeschaltet")
        case .doesNotApply: String(localized: "Geht nur mit der ganzen Mediathek")
        }
    }

    private static func fault(_ topic: SelfCheckSummary.Topic) -> String {
        switch topic {
        case .noTripIsLost: String(localized: "Eine Reise oder einige ihrer Fotos fehlen gerade.")
        case .noPhotoInTwoTrips: String(localized: "Einige Fotos stecken gerade in zwei Reisen.")
        case .detailsFit: String(localized: "Zeitraum, Titelbild oder Name passt gerade nicht.")
        case .sameNumberEverywhere: String(localized: "Auf zwei Seiten stehen gerade verschiedene Zahlen.")
        case .sameAgain: String(localized: "Eine zweite Analyse ergab etwas anderes.")
        }
    }

    /// Why a trip is a hint: "An 3 Tagen gibt es auch Fotos von zu Hause."
    static func reason(_ comparison: SelfCheckComparison) -> String {
        let count = comparison.days.count
        return comparison.reason == .photosAtHomeDuringTrip
            ? String(localized: "An \(count) \(count.formatted()) Tagen gibt es auch Fotos von zu Hause.") : reason(comparison.reason)
    }

    /// The same before the days are counted.
    static func reason(_ kind: SelfCheckKind) -> String {
        switch kind {
        case .jumpOnOneDay: String(localized: "Zu wenig Zeit für den Weg von zu Hause.")
        case .farDayTripBetweenPhotosAtHome: String(localized: "Am selben Tag gibt es davor und danach Fotos von zu Hause.")
        default: String(localized: "An mehreren Tagen gibt es auch Fotos von zu Hause.")
        }
    }

    static var futurePhotos: String { String(localized: "Fotos mit Datum in der Zukunft") }
}
