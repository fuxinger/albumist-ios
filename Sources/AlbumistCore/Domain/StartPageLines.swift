import Foundation

/// "Bescheid sagen, wenn fertig" on the analysis card (decision 3B, 16.11.): Albumist no longer
/// asks for notifications at the start of the analysis, two iOS questions in a row are easily
/// declined (and a "no" can only be undone in the iOS settings). It asks on the card, once the
/// analysis takes a while, so the user sees what the notification is for; iOS asks after the tap.
public enum FinishNotice: Equatable, Sendable {
    /// "Bescheid sagen, wenn fertig".
    case offer
    /// Allowed on the card in this visit: "Albumist sagt Bescheid, wenn die Analyse fertig ist."
    case promised

    /// What iOS knows about Albumist's notifications.
    public enum Permission: Equatable, Sendable {
        case notAsked
        case allowed
        case denied
    }

    /// The analysis takes at least this long still before the card offers it.
    public static let minimumWait: TimeInterval = 120

    /// - Parameters:
    ///   - runGoesOn: the analysis runs or waits for the device and goes on by itself (not
    ///     paused, not a quick check for new photos, not the overnight refinement).
    ///   - finish: the expected end (`FinishEstimate`); nil while there is none.
    ///   - now: the moment the card is drawn (the tests pass their own).
    ///   - firstAnalysis: the first analysis, which takes long anyway: offered before its first
    ///     estimate.
    ///   - allowedHere: the user allowed it on this card in this visit.
    public static func make(runGoesOn: Bool, finish: Date?, now: Date = .now, firstAnalysis: Bool,
                            permission: Permission, allowedHere: Bool) -> FinishNotice? {
        guard runGoesOn else { return nil }
        switch permission {
        case .denied:
            return nil
        case .allowed:
            return allowedHere ? .promised : nil
        case .notAsked:
            if let finish { return finish.timeIntervalSince(now) >= minimumWait ? .offer : nil }
            return firstAnalysis ? .offer : nil
        }
    }
}

/// The analysis line of the settings when no analysis runs (overview draft B, 19.11.; on the start page until E30-134):
/// one line, the details in the sheet "Analyse".
///
/// One statement per state (design panel A144, D-19): "Noch nicht gezählt · Die Zahl kommt,
/// sobald die Analyse weiterläuft." stood right above "Analyse aktuell" with its check mark, and
/// three of the panel's readers saw two answers to one question. So the line says done only
/// once the analysis went through (`wentThrough`, the fact the count card reads,
/// `SortedCountCard.Input.wentThrough`), and there is no line without a photo: before the
/// analysis counted one, the count card above says what comes; once it went through, the card
/// for an empty library says it ("Noch keine Fotos … Neue Fotos erkennt Albumist von selbst."),
/// where "Analyse aktuell · Gerade eben geprüft" said the same once more below it.
public enum AnalysisDoneLine: Equatable, Sendable {
    /// "Alle 14.381 Fotos analysiert".
    case all(photos: Int)
    /// The analysis ended part way (cut off, or photos it could not read yet): "58 von 246 Fotos
    /// analysiert", never "Analyse fertig" (second review of the start page).
    case partly(analyzed: Int, photos: Int)
    /// "Fertig, 1 Foto ließ sich nicht lesen": all that is open are photos given up (read three times, then once a week,
    /// `ContentAnalysis.isGivenUp`). Done, with its check mark: one photo kept the hourglass and "Den Rest holt Albumist
    /// später nach" for five weeks (Z490, Fuchs 23.12.2026). Town names still open do not hold it back; the sheet says them.
    /// Only for a few (`isFew`): on a new iPhone, with most photos still in iCloud, it said "Fertig" over a tenth of them (Z659).
    case unreadable(photos: Int)
    /// "Analyse fertig" / "Den Rest holt Albumist später nach": every photo analysed, and a
    /// photo that could not be read yet, places without a city name, documents only in iCloud
    /// or photos still without the labels of a new area follow later. Each with its count in
    /// the sheet.
    case restLater

    /// Nil when the line has nothing of its own to say: no photo, or every photo looked at while
    /// the analysis has not gone through (it goes on by itself, and the count card says the
    /// count comes with it: no "Alle 246 Fotos analysiert" with a check mark under "Noch nicht
    /// gezählt").
    ///
    /// `givenUp`: of the photos not analysed, those given up as unreadable.
    public static func make(photos: Int, analyzed: Int, givenUp: Int, later: Int, wentThrough: Bool) -> AnalysisDoneLine? {
        if photos == 0 { return nil }
        if analyzed < photos {
            if wentThrough, givenUp > 0, analyzed > 0, analyzed + givenUp >= photos, isFew(givenUp, of: photos) { return .unreadable(photos: givenUp) }
            return .partly(analyzed: analyzed, photos: photos)
        }
        guard wentThrough else { return nil }
        return later == 0 ? .all(photos: photos) : .restLater
    }

    /// So few that the library counts as read: one in a hundred, and three in a small one.
    static func isFew(_ givenUp: Int, of photos: Int) -> Bool { givenUp <= max(3, photos / 100) }

    /// Something follows: the line below says "Den Rest holt Albumist später nach" instead of
    /// when Albumist last looked.
    public var restFollows: Bool {
        switch self {
        case .partly, .restLater: true
        case .all, .unreadable: false
        }
    }

    /// The analysis is done: the line's check mark. A line that stopped part way waits for the
    /// rest, as the count card's hourglass does, and never shows the sign of done beside "58 von
    /// 246" (D-19).
    public var isDone: Bool {
        switch self {
        case .all, .unreadable, .restLater: true
        case .partly: false
        }
    }
}
