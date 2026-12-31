import Foundation

/// The folder Albumist shares with its sun widget (A254, E30-203): the plan, the pictures of the next days, and the widget's own record.
/// Everything in it was made from photos and can be made again; nothing of it is a photo of the library, and nothing leaves the iPhone.
public struct SunWidgetFolder: Sendable {
    public let root: URL

    public init(_ root: URL) { self.root = root }

    /// The name of the folder at Apple; both programs have the right to it (`App/Signing`).
    public static let group = "group.app.albumist.ios"

    #if canImport(Darwin)
    /// Nil where the program lacks the right to the folder.
    public static let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        .map { SunWidgetFolder($0.appending(path: "sun-widget")) }
    #else
    public static let shared: SunWidgetFolder? = nil
    #endif

    /// Encrypted by iOS and readable after the first unlocking since the iPhone was switched on: at midnight the widget needs the new
    /// day's picture while the iPhone lies locked, as otherwise yesterday's date would greet its user.
    #if canImport(Darwin)
    static let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
    #else
    static let options: Data.WritingOptions = [.atomic]
    #endif

    private var plan: URL { root.appending(path: "plan.json") }
    private var notes: URL { root.appending(path: "notes.json") }
    private var record: URL { root.appending(path: "record.json") }
    private var scenes: URL { root.appending(path: "scenes") }

    /// One picture's file: `layer` is `back`, `sun`, `front` or `ink`.
    public func file(_ layer: String, of picture: Int, in scene: String) -> URL {
        scenes.appending(path: scene).appending(path: "\(picture)-\(layer)")
    }

    // MARK: The app writes

    /// One layer of one picture, on its way into the folder.
    public struct File: Sendable {
        public var layer: String
        public var picture: Int
        public var data: Data

        public init(_ layer: String, _ picture: Int, _ data: Data) { (self.layer, self.picture, self.data) = (layer, picture, data) }
    }

    /// Puts a scene's files in place, all at once: a widget that reads meanwhile finds the whole scene or none.
    public func add(scene: String, files: [File]) throws {
        try prepare()
        let making = root.appending(path: "making-\(UUID().uuidString)"), manager = FileManager.default
        try manager.createDirectory(at: making, withIntermediateDirectories: true)
        do {
            for file in files { try file.data.write(to: making.appending(path: "\(file.picture)-\(file.layer)"), options: Self.options) }
            let place = scenes.appending(path: scene)
            if manager.fileExists(atPath: place.path) { try manager.removeItem(at: place) }
            try manager.moveItem(at: making, to: place)
        } catch {
            try? manager.removeItem(at: making)
            throw error
        }
    }

    /// The new plan, then away with every scene it does not name. The plan comes first: a widget never reads one whose pictures are gone.
    /// Where it cannot be written (no room on the iPhone), what it does not name goes all the same, which makes room; a photo the user deleted
    /// stayed there otherwise (BEFUNDE Z791). If it cannot be written then either, the old plan goes too, as its pictures are gone.
    public func put(_ new: SunWidgetPlan) throws {
        defer { clean(keeping: new.sceneNames) }
        let data = try JSONEncoder().encode(new)
        do {
            try prepare()
            try data.write(to: plan, options: Self.options)
        } catch {
            clean(keeping: new.sceneNames)
            do { try data.write(to: plan, options: Self.options) } catch {
                try? FileManager.default.removeItem(at: plan)
                throw error
            }
        }
    }

    private func clean(keeping names: Set<String>) {
        let manager = FileManager.default
        for scene in (try? manager.contentsOfDirectory(atPath: scenes.path)) ?? [] where !names.contains(scene) {
            try? manager.removeItem(at: scenes.appending(path: scene))
        }
        for rest in (try? manager.contentsOfDirectory(atPath: root.path)) ?? [] where rest.hasPrefix("making-") {
            try? manager.removeItem(at: root.appending(path: rest))
        }
    }

    private func prepare() throws {
        try FileManager.default.createDirectory(at: scenes, withIntermediateDirectories: true)
        #if canImport(Darwin)
        var folder = root, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        #endif
    }

    /// Takes everything away that came from the library; the widget's own numbers stay.
    public func clear() throws {
        let manager = FileManager.default
        for url in [plan, scenes, notes] where manager.fileExists(atPath: url.path) { try manager.removeItem(at: url) }
        clean(keeping: [])
    }

    /// Whether a scene's pictures are there: a plan alone does not say so (BEFUNDE Z779).
    public func hasScene(_ name: String) -> Bool { FileManager.default.fileExists(atPath: scenes.appending(path: name).path) }

    /// How many bytes the pictures take.
    public var bytes: Int {
        let files = FileManager.default.enumerator(at: scenes, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])
        var sum = 0
        while let file = files?.nextObject() as? URL {
            guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), values.isRegularFile == true else { continue }
            sum += values.fileSize ?? 0
        }
        return sum
    }

    public func readNotes() -> SunWidgetNotes {
        (try? Data(contentsOf: notes)).flatMap { try? JSONDecoder().decode(SunWidgetNotes.self, from: $0) } ?? SunWidgetNotes()
    }

    /// Where they cannot be written, the old ones go: they may say that all is done when it is not.
    public func write(_ new: SunWidgetNotes) {
        do {
            try prepare()
            try JSONEncoder().encode(new).write(to: notes, options: Self.options)
        } catch { try? FileManager.default.removeItem(at: notes) }
    }

    // MARK: The widget reads

    /// Nil: none, one of another version, or the iPhone was not unlocked since it was switched on.
    public func readPlan() -> SunWidgetPlan? {
        guard let data = try? Data(contentsOf: plan), let read = try? JSONDecoder().decode(SunWidgetPlan.self, from: data) else { return nil }
        return read.version == SunWidgetPlan.version ? read : nil
    }

    public func readRecord() -> SunWidgetRecord? {
        (try? Data(contentsOf: record)).flatMap { try? JSONDecoder().decode(SunWidgetRecord.self, from: $0) }
    }

    public func write(_ new: SunWidgetRecord) {
        try? prepare()
        try? JSONEncoder().encode(new).write(to: record, options: Self.options)
    }
}
