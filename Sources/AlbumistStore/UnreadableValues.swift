import Foundation
import AlbumistCore

// MARK: Values a start cannot read

/// A value of the user's that this build cannot read (damage inside the value, or the shape of a
/// later version after going back to an earlier build) used to end every start: "Neu aufbauen"
/// brought the same bytes back from the copy (audit 9.12.2026, N-03, BX149). Now a start sets such a
/// value aside, unchanged, under a key of its own and goes on without it (`StartValues` in the
/// engine names the values and how the app reads them; the app says what was set aside).
extension AlbumistStore {
    /// Where a value set aside is kept: `unreadable.<key>.<time>`. A value of the user's like any
    /// other, so the copy for the device backup keeps it as it is; nothing reads it.
    public static let setAsidePrefix = "unreadable."

    static func setAsideKey(for key: String, now: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return "\(setAsidePrefix)\(key).\(formatter.string(from: now))"
    }

    /// The keys of the values set aside so far (diagnostics report).
    public func setAsideValueKeys() throws -> [String] {
        try db.query("SELECT key FROM settings WHERE key LIKE 'unreadable.%' ORDER BY key").compactMap { $0["key"]?.string }
    }

    /// Sets the value under `key` aside, unchanged, when this build cannot read it as `T` the way the
    /// app reads it: with the fields added since taken from `defaults` (`value(_:forKey:defaults:)`),
    /// or as it is (`value(_:forKey:)`). Only a value that cannot be decoded counts; an error of the
    /// database is thrown. `keeping` says what stays under `key` instead, made from the bytes nobody can read (the choices on
    /// privacy of the settings); without it nothing does. Returns whether the value was set aside.
    @discardableResult
    public func setAsideIfUnreadable<T: Codable>(_ type: T.Type, forKey key: String, defaults: T? = nil, now: Date = Date(),
                                                 keeping: (@Sendable (Data) -> T)? = nil) throws -> Bool {
        try setAside(key, now: now) { data in
            do {
                if let defaults {
                    _ = try StoredDefaults.decode(T.self, from: data, defaults: defaults, encoder: encoder, decoder: decoder)
                } else {
                    _ = try decoder.decode(T.self, from: data)
                }
                return .readable
            } catch is DecodingError {
                return .unreadable(keeping: try keeping.map { try json($0(data)) })
            }
        }
    }

    /// The same for a value with one entry per suggestion (the decisions, the names): the whole value
    /// is set aside unchanged, and the entries this build can read stay under `key`, so one entry of
    /// a later version does not take all others with it.
    @discardableResult
    public func setAsideIfUnreadable<V: Codable & Sendable>(entriesOf type: [AlbumistID: V].Type, forKey key: String,
                                                            now: Date = Date()) throws -> Bool {
        try setAside(key, now: now) { data in
            do {
                _ = try decoder.decode([AlbumistID: V].self, from: data)
                return .readable
            } catch is DecodingError {
                let entries = (try? decoder.decode([AlbumistID: Lenient<V>].self, from: data))?.compactMapValues(\.value) ?? [:]
                return .unreadable(keeping: entries.isEmpty ? nil : try json(entries))
            }
        }
    }

    /// The same for a list (the identities of the trips): the whole value is set aside unchanged,
    /// and the elements this build can read stay under `key`, in their order.
    @discardableResult
    public func setAsideIfUnreadable<E: Codable & Sendable>(elementsOf type: [E].Type, forKey key: String,
                                                            now: Date = Date()) throws -> Bool {
        try setAside(key, now: now) { data in
            do {
                _ = try decoder.decode([E].self, from: data)
                return .readable
            } catch is DecodingError {
                let elements = (try? decoder.decode([Lenient<E>].self, from: data))?.compactMap(\.value) ?? []
                return .unreadable(keeping: elements.isEmpty ? nil : try json(elements))
            }
        }
    }

    private enum Readability {
        case readable
        /// `keeping`: what stays under the key (nil: the key is removed).
        case unreadable(keeping: SQLValue?)
    }

    private func setAside(_ key: String, now: Date, check: (Data) throws -> Readability) throws -> Bool {
        guard let data = try db.query("SELECT payload FROM settings WHERE key = ?", [.text(key)]).first?["payload"]?.data else { return false }
        guard case .unreadable(let keeping) = try check(data) else { return false }
        // One transaction: the value is either still under its key or kept aside, never lost.
        try db.durably {
            try db.transaction {
                try db.execute("INSERT OR REPLACE INTO settings (key, payload) VALUES (?, ?)",
                               [.text(Self.setAsideKey(for: key, now: now)), .blob(data)])
                if let keeping {
                    try db.execute("INSERT OR REPLACE INTO settings (key, payload) VALUES (?, ?)", [.text(key), keeping])
                } else {
                    try db.execute("DELETE FROM settings WHERE key = ?", [.text(key)])
                }
            }
        }
        return true
    }
}
