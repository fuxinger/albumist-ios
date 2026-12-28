import Foundation

/// Which way to a photo's own light is still worth going (`BrightCopies`, A194). Photos hands out a photo that is HDR by itself;
/// one whose light lies beside the ordinary picture in its file (a gain map, as the iPhone's camera writes it) may come
/// without it. Then the file itself is looked at, but only where one photo is what the screen is about: it is read whole,
/// which is too much for a page of cards or tiles. Nothing is asked twice about a photo that has no light.
public struct KnownPhotoLight: Sendable {
    public enum Way: Sendable {
        case photos, file
        /// Nothing more to find.
        case nowhere
    }

    /// Photos without light, by id and last change: whether their file was looked at too.
    private var without: [String: Bool] = [:]
    private let limit: Int

    public init(limit: Int = 20_000) { self.limit = max(limit, 1) }

    /// - Parameter readsFile: Whether the file may be looked at for this place (`PhotoLight.readsFile`).
    public func way(to version: String, readsFile: Bool) -> Way {
        guard let sawFile = without[version] else { return .photos }
        return readsFile && !sawFile ? .file : .nowhere
    }

    /// Photos handed the photo out without light; `sawFile`: neither does its file have any.
    public mutating func found(nothingFor version: String, sawFile: Bool) {
        if without[version] == nil, without.count >= limit { without = [:] }
        without[version] = sawFile || without[version] == true
    }

    public mutating func forget() { without = [:] }
}
