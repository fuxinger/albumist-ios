import Foundation
import Testing
@testable import AlbumistCore

/// What the user decided about the reminders (`ReminderSettings`) and when they are asked (`TripReminderQuestion`).
@Suite("Reminders the user wants")
struct ReminderSettingsTests {
    static func roundTrip(_ settings: OrganizationSettings) throws -> OrganizationSettings {
        try JSONDecoder().decode(OrganizationSettings.self, from: JSONEncoder().encode(settings))
    }

    @Test("Off until asked; stored and read again as they were")
    func stored() throws {
        var settings = OrganizationSettings()
        #expect(settings.reminders.isOn == nil)
        #expect(try Self.roundTrip(settings) == settings)
        settings.reminders.isOn = false
        settings.reminders.mute(id("a"), days: 100...110)
        settings.reminders.mute(id("b"), days: -4...0)
        let read = try Self.roundTrip(settings)
        #expect(read == settings)
        #expect(read.reminders.isMuted(id("b"), days: -4...0))
    }

    /// Settings of the build before know nothing of reminders: nothing else of them is lost.
    @Test("Settings stored before A158 get the standard ones")
    func olderSettings() throws {
        var old = OrganizationSettings()
        old.privacy.allowOnlineGeocoding = false
        var fields = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        #expect(fields.removeValue(forKey: "reminders") != nil)
        let data = try JSONSerialization.data(withJSONObject: fields)
        let read = try StoredDefaults.decode(
            OrganizationSettings.self, from: data, defaults: OrganizationSettings(), encoder: JSONEncoder(), decoder: JSONDecoder()
        )
        #expect(read == old)
    }

    @Test("A trip left out stays so when it is split, put together or found under a new id")
    func leftOut() {
        var reminders = ReminderSettings(isOn: true)
        reminders.mute(id("a"), days: 100...110)
        #expect(reminders.isMuted(id("a"), days: 100...110))
        #expect(reminders.isMuted(id("a"), days: 300...310), "the id alone is enough")
        #expect(reminders.isMuted(id("new"), days: 100...110))
        #expect(reminders.isMuted(id("new"), days: 104...110), "the later part")
        #expect(reminders.isMuted(id("new"), days: 90...110), "together with the one before")
        #expect(reminders.isMuted(id("new"), days: 100...101))
        #expect(!reminders.isMuted(id("next"), days: 110...118), "it only begins on the day this one ends")
        #expect(!reminders.isMuted(id("before"), days: 92...100))
        #expect(!reminders.isMuted(id("other"), days: 120...130))
    }

    @Test("Wanted again: whatever left it out is gone, other trips stay left out")
    func wantedAgain() {
        var reminders = ReminderSettings(isOn: true)
        reminders.mute(id("a"), days: 100...110)
        reminders.mute(id("b"), days: 111...115)
        reminders.mute(id("c"), days: 200...210)
        reminders.unmute(id("both"), days: 100...115)
        #expect(!reminders.isMuted(id("both"), days: 100...115))
        #expect(!reminders.isMuted(id("a"), days: 100...110))
        #expect(reminders.isMuted(id("c"), days: 200...210))
        #expect(reminders.isOn == true)
    }

    @Test("A trip left out and split later: wanting one part back leaves the other one out (BEFUNDE Z792)")
    func onePartWantedAgain() {
        let parts = [id("trip"): 100...105, id("second"): 106...110, id("other"): 200...210]
        for (wanted, stays) in [("second", "trip"), ("trip", "second")] {
            var reminders = ReminderSettings(isOn: true)
            reminders.mute(id("trip"), days: 100...110)
            reminders.unmute(id(wanted), days: parts[id(wanted)] ?? 0...0, others: parts)
            #expect(!reminders.isMuted(id(wanted), days: parts[id(wanted)] ?? 0...0))
            #expect(reminders.isMuted(id(stays), days: parts[id(stays)] ?? 0...0) && !reminders.isMuted(id("other"), days: 200...210))
        }
        // The same trip, whose days the analysis moved a little: nothing of it stays behind.
        var moved = ReminderSettings(isOn: true)
        moved.mute(id("trip"), days: 100...110)
        moved.unmute(id("trip"), days: 100...108, others: [id("trip"): 100...108, id("next"): 110...118])
        #expect(!moved.isMuted(id("trip"), days: 100...110) && !moved.isMuted(id("next"), days: 110...118))
    }

    @Test("A copy never brings back a reminder the user said no to meanwhile")
    func copies() {
        var copy = ReminderSettings(isOn: true), meanwhile = ReminderSettings(isOn: false)
        copy.mute(id("a"), days: 1...3)
        meanwhile.mute(id("b"), days: 10...13)
        let kept = copy.keepingQuieterChoices(of: meanwhile)
        #expect(kept.isOn == false)
        #expect(kept.isMuted(id("a"), days: 1...3) && kept.isMuted(id("b"), days: 10...13))
        #expect(copy.keepingQuieterChoices(of: ReminderSettings()).isOn == true, "not asked meanwhile is no answer")
        #expect(ReminderSettings(isOn: false).keepingQuieterChoices(of: ReminderSettings(isOn: true)).isOn == false)
        #expect(ReminderSettings().keepingQuieterChoices(of: ReminderSettings(isOn: true)).isOn == true, "answered meanwhile")
    }

    @Test("Settings this build cannot read as a whole still say which trips are left out")
    func unreadable() throws {
        var settings = OrganizationSettings()
        settings.reminders.isOn = true
        settings.reminders.mute(id("a"), days: 1...3)
        var fields = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any])
        fields["trips"] = "of a later version"
        let kept = OrganizationSettings.afterUnreadable(try JSONSerialization.data(withJSONObject: fields))
        #expect(kept.reminders == settings.reminders)
        fields["reminders"] = ["isOn": "of a later version"]
        #expect(OrganizationSettings.afterUnreadable(try JSONSerialization.data(withJSONObject: fields)).reminders.isOn == nil)
        #expect(OrganizationSettings.afterUnreadable(nil).reminders.isOn == nil)
    }

    // MARK: - The question

    static func input(
        _ isOn: Bool? = nil, _ permission: FinishNotice.Permission? = .notAsked, hasTrip: Bool = true, filmPlayed: Bool = true,
        isAnniversary: Bool = false, isBusy: Bool = false
    ) -> TripReminderQuestion.Input {
        .init(isOn: isOn, permission: permission, hasTrip: hasTrip, filmPlayed: filmPlayed, isAnniversary: isAnniversary, isBusy: isBusy)
    }

    @Test("Asked once, after the first film or on the first trip's day")
    func question() {
        #expect(TripReminderQuestion.asks(Self.input()))
        #expect(TripReminderQuestion.asks(Self.input(nil, .allowed)))
        #expect(TripReminderQuestion.asks(Self.input(filmPlayed: false, isAnniversary: true)))
        #expect(!TripReminderQuestion.asks(Self.input(filmPlayed: false)), "not before a trip was lived through")
        #expect(!TripReminderQuestion.asks(Self.input(false)), "no is for good")
        #expect(!TripReminderQuestion.asks(Self.input(true, .allowed)))
        #expect(!TripReminderQuestion.asks(Self.input(hasTrip: false)))
        #expect(!TripReminderQuestion.asks(Self.input(isBusy: true)))
    }

    @Test("Turned off in iOS it is not asked, on a new iPhone after a yes it is")
    func permission() {
        #expect(!TripReminderQuestion.asks(Self.input(nil, .denied)))
        #expect(!TripReminderQuestion.asks(Self.input(true, .denied)))
        #expect(!TripReminderQuestion.asks(Self.input(nil, nil)), "iOS did not answer yet")
        #expect(TripReminderQuestion.asks(Self.input(true, .notAsked, filmPlayed: false)))
        #expect(!TripReminderQuestion.asks(Self.input(false, .notAsked)))
    }
}

/// An id written out, for these tests.
func id(_ text: String) -> AlbumistID { AlbumistID(text) }
