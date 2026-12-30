import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
@testable import AlbumistSunWidget

/// What lies in the folder the sun widget shares with Albumist (A254, E30-203).
extension SunWidgetTimelineTests {
    private func folder(_ body: (SunWidgetFolder) throws -> Void) rethrows {
        let root = FileManager.default.temporaryDirectory.appending(path: "sun-widget-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try body(SunWidgetFolder(root))
    }

    @Test("What the app writes the widget reads, and pictures no plan names are gone")
    func written() throws {
        try folder { folder in
            #expect(folder.readPlan() == nil && folder.bytes == 0)
            for name in ["a", "b", "c", "d", "old"] { try folder.add(scene: name, files: [.init("back", 0, Data([1, 2, 3])), .init("sun", 9, Data([4]))]) }
            try folder.put(Self.plan)
            #expect(folder.readPlan() == Self.plan)
            #expect(folder.hasScene("a") && !folder.hasScene("old") && folder.bytes == 16)
            #expect(try Data(contentsOf: folder.file("sun", of: 9, in: "a")) == Data([4]))
            // The same scene once more replaces the one before.
            try folder.add(scene: "a", files: [.init("back", 0, Data([9]))])
            #expect(try Data(contentsOf: folder.file("back", of: 0, in: "a")) == Data([9]))
            #expect(!FileManager.default.fileExists(atPath: folder.file("sun", of: 9, in: "a").path))
        }
    }

    /// A folder in the file's place stands for a write that fails, as on an iPhone without room.
    static func blocks(_ name: String, in folder: SunWidgetFolder) throws {
        let place = folder.root.appending(path: name)
        try? FileManager.default.removeItem(at: place)
        try FileManager.default.createDirectory(at: place.appending(path: "full"), withIntermediateDirectories: true)
    }

    @Test("Where the plan cannot be written, what it does not name goes all the same, and the next one can be written")
    func full() throws {
        try folder { folder in
            for name in ["a", "b", "c", "d"] { try folder.add(scene: name, files: [.init("back", 0, Data([1]))]) }
            try folder.put(Self.plan)
            try Self.blocks("plan.json", in: folder)
            let new = Self.plan.tidied(showsAppointments: false) { $0.name != "a" }
            #expect(throws: (any Error).self) { try folder.put(new) }
            #expect(!folder.hasScene("a") && folder.hasScene("b") && folder.readPlan() == nil)
            try folder.put(new)
            #expect(folder.readPlan() == new)
            // Notes that cannot be written may not go on saying that all is done.
            var notes = SunWidgetNotes()
            notes.done = "today"
            folder.write(notes)
            #expect(folder.readNotes().done == "today")
            try Self.blocks("notes.json", in: folder)
            folder.write(notes)
            #expect(folder.readNotes() == SunWidgetNotes())
        }
    }

    @Test("Everything from the library can be taken away at once; the numbers of the report stay")
    func cleared() throws {
        try folder { folder in
            try folder.add(scene: "a", files: [.init("back", 0, Data([1]))])
            try folder.put(Self.plan)
            var record = SunWidgetRecord()
            record.loading(.large, isPrepared: true, readsCalendar: true, memory: nil)
            folder.write(record)
            try folder.clear()
            #expect(folder.readPlan() == nil && !folder.hasScene("a") && folder.bytes == 0 && folder.readRecord() == record)
            try folder.clear()
        }
    }

    @Test("A broken or a foreign file is no plan")
    func foreign() throws {
        try folder { folder in
            try folder.put(Self.plan)
            for text in ["", "{", "{\"version\":1}", String(repeating: "x", count: 9999)] {
                try Data(text.utf8).write(to: folder.root.appending(path: "plan.json"))
                #expect(folder.readPlan() == nil)
            }
        }
    }
}
