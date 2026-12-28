import AppIntents
import SwiftUI
import UIKit
import WidgetKit

/// Where the trial keeps its notes. The simulator's programs see the Mac's own folder; otherwise the folder both programs share.
enum Ablage {
    static let gruppe = "group.app.albumist.widgetprobe"
    static let ordner: String = {
        if FileManager.default.isWritableFile(atPath: "/tmp/probe") { return "/tmp/probe/" }
        return (FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: gruppe)?.path ?? NSTemporaryDirectory()) + "/"
    }()
    private static let schloss = NSLock()

    static func notiere(_ text: String) {
        schloss.lock()
        defer { schloss.unlock() }
        let path = ordner + "out/zeiten.txt", line = String(format: "%.3f %@ %@\n", Date().timeIntervalSince1970, ProcessInfo.processInfo.processName, text)
        if let file = FileHandle(forWritingAtPath: path) {
            file.seekToEndOfFile()
            file.write(Data(line.utf8))
            try? file.close()
        } else {
            try? Data(line.utf8).write(to: URL(fileURLWithPath: path))
        }
    }

    static func probe() -> Probe {
        for path in [ordner + "probe.json", Bundle.main.path(forResource: "probe", ofType: "json", inDirectory: "Fotos") ?? ""] {
            if let data = FileManager.default.contents(atPath: path), let probe = try? JSONDecoder().decode(Probe.self, from: data) { return probe }
        }
        return Probe(fotos: [:], folge: [], schritt: 3, beginn: 0, fest: [:])
    }

    /// Whether the shade of a size is up. "l" the toggle's large widget, "lB" the button's, and so on.
    static func offen(_ groesse: String) -> Bool { stand()[groesse] ?? false }
    static func setze(_ groesse: String, _ auf: Bool) {
        var neu = stand()
        neu[groesse] = auf
        try? JSONEncoder().encode(neu).write(to: URL(fileURLWithPath: ordner + "stand.json"), options: .atomic)
    }
    private static func stand() -> [String: Bool] {
        FileManager.default.contents(atPath: ordner + "stand.json").flatMap { try? JSONDecoder().decode([String: Bool].self, from: $0) } ?? [:]
    }

    static func lies(_ name: String) -> UIImage? {
        Bundle.main.path(forResource: name, ofType: "webp", inDirectory: "Fotos").flatMap { UIImage(contentsOfFile: $0) }
    }
}

/// The widget's memory: the largest footprint of its process, looked at every few milliseconds after each new timeline.
enum Speicher {
    private nonisolated(unsafe) static var ende = 0.0
    private nonisolated(unsafe) static var hoechster: UInt64 = 0
    private nonisolated(unsafe) static var laeuft = false

    static func jetzt() -> UInt64 {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }

    static func beobachte(_ wort: String) {
        Ablage.notiere("\(wort) speicher \(jetzt() / 1024) KB")
        ende = Date().timeIntervalSince1970 + 6
        guard !laeuft else { return }
        laeuft = true
        Thread.detachNewThread {
            while Date().timeIntervalSince1970 < ende {
                let now = jetzt()
                if now > hoechster + 262_144 {
                    hoechster = now
                    Ablage.notiere("hoechster speicher \(now / 1024) KB")
                }
                usleep(4000)
            }
            laeuft = false
        }
    }
}

/// The shade goes up or down: a tap in the widget, or the grip.
struct Rollo: AppIntent {
    static let title: LocalizedStringResource = "Rollo"
    static let isDiscoverable = false
    @Parameter(title: "Größe") var groesse: String
    @Parameter(title: "Auf") var auf: Bool

    init() {}
    init(groesse: String, auf: Bool) {
        self.groesse = groesse
        self.auf = auf
    }

    func perform() async throws -> some IntentResult {
        Ablage.notiere("intent \(groesse) auf=\(auf)")
        Ablage.setze(groesse, auf)
        if let wait = Ablage.probe().nachlauf, wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }
        Ablage.notiere("intent \(groesse) fertig")
        return .result()
    }
}
