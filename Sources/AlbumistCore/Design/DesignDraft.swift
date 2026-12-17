import Foundation

/// Which design the start page "Reisen" and a trip's page show (Fuchs 17.12.2026: „Ja nur Reisen und Reise seiten von
/// beiden“, after „Aufwändig beide zu bauen um am Handy zu testen?“): today's, draft A „Plakat“ (E1/E2 of A144, version 2)
/// or draft B „Reisebuch“ (A151, version 3), so he compares both with his own trips on his iPhone before he answers the
/// card „Entwurf A oder B für Reisen und Film?“. Only the start page "Reisen" and a trip's page change, never the film's
/// first and last card, and nothing of what the app does with the photos: the same suggestions, the same buttons with the
/// same ways into Photos. Behind the settings' hidden section „Entwurf (Test)“ in Fuchs' own builds only
/// (`.github/hidden-switches.json`); today's design stays the standard, and anything unknown or not set is today's, so a
/// UI test or a tester never gets a draft by chance. Once he has chosen, the other draft and the switch go again.
public enum DesignDraft: String, CaseIterable, Hashable, Sendable {
    /// The start page and the trip's page exactly as main shows them.
    case today
    /// Draft A „Plakat“: the big trip with its title on the photo, the trips on a shelf without "Anlegen", a trip's page
    /// that plays first.
    case a
    /// Draft B „Reisebuch“: the film offer as a bookmark, the trips as chapters by year in their own colours, a trip's page
    /// read as a chapter, its days with at most five photos each.
    case b

    /// From the user defaults' raw value; today's for nil or anything unknown.
    public init(stored: String?) {
        self = stored.flatMap(DesignDraft.init(rawValue:)) ?? .today
    }

    /// From a UI test's launch arguments: the value after `flag` ("a", "b"); today's without it or for anything unknown.
    public init(arguments: [String], flag: String) {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else {
            self = .today
            return
        }
        self.init(stored: arguments[index + 1].lowercased())
    }

    /// "Deine Welt" under the trips (Fuchs 16.12.2026, E30-71 „Welt unter den Reisen“), in both drafts; today's page keeps
    /// it on top until he has chosen.
    public var worldBelowTrips: Bool { self != .today }

    /// The start page keeps every trip of its shelf for the book's chapters (`StartPage.everyTrip`): draft B only, whose
    /// earlier years are rows of their own however many trips there are.
    public var keepsEveryTrip: Bool { self == .b }
}
