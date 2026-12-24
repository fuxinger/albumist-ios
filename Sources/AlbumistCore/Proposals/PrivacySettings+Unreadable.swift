import Foundation

// MARK: The choices on privacy of settings this build cannot read

/// Settings that cannot be read as a whole (damage, or the shape of a later version after going back to an earlier build)
/// used to give way to the standard ones, and those ask Apple for place names: whoever had turned "Orte online genauer
/// bestimmen" off got it back on, and the run after that start sent places (second review of 22.12.2026, M5). Now the
/// choices are read one by one, and one nobody can read any more counts as the more private one.
extension PrivacySettings {
    /// Every switch on its more private side: off (`switches`).
    public static var mostPrivate: PrivacySettings {
        var choices = PrivacySettings()
        for path in switches { choices[keyPath: path] = false }
        return choices
    }

    /// The name each switch is stored under (a test holds them to what is stored).
    static var storedNames: [String: WritableKeyPath<PrivacySettings, Bool>] {
        ["includeHiddenAssets": \.includeHiddenAssets, "allowNetworkForAnalysis": \.allowNetworkForAnalysis,
         "allowCellularDownloads": \.allowCellularDownloads, "allowOnlineGeocoding": \.allowOnlineGeocoding,
         "useAppleMaps": \.useAppleMaps]
    }

    /// The choices that `settings` (stored settings this build cannot read as a whole) still holds in a readable shape: a
    /// switch that is there but no yes or no is off, one that was not stored yet has its standard value. `nil` when there
    /// are no choices to read.
    public static func readable(in settings: Data) -> PrivacySettings? {
        (try? JSONDecoder().decode(Stored.self, from: settings))?.privacy
    }

    private struct Stored: Decodable {
        var privacy = PrivacySettings()

        init(from decoder: any Decoder) throws {
            let choices = try decoder.container(keyedBy: StoredName.self)
                .nestedContainer(keyedBy: StoredName.self, forKey: StoredName(stringValue: "privacy"))
            for (name, path) in PrivacySettings.storedNames where choices.contains(StoredName(stringValue: name)) {
                privacy[keyPath: path] = (try? choices.decode(Bool.self, forKey: StoredName(stringValue: name))) ?? false
            }
            let albums = StoredName(stringValue: "excludedAlbumIDs")
            privacy.excludedAlbumIDs = (try? choices.decode(Set<CollectionID>.self, forKey: albums)) ?? []
        }
    }
}

/// A value under any name.
private struct StoredName: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

extension OrganizationSettings {
    /// What the app goes on with when it cannot read the settings: the standard ones, with the choices on privacy that
    /// `settings` still holds, else the most private ones. `nil`: nothing is known about them (a copy that cannot be read).
    public static func afterUnreadable(_ settings: Data?) -> OrganizationSettings {
        var standard = OrganizationSettings()
        standard.privacy = settings.flatMap(PrivacySettings.readable(in:)) ?? .mostPrivate
        // No reminder of a trip the user wanted none of; without anything to read there are none at all until the user is asked again.
        standard.reminders = settings.flatMap(ReminderSettings.readable(in:)) ?? ReminderSettings()
        return standard
    }
}
