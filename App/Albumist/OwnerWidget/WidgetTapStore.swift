#if ALBUMIST_OWNER
import Foundation
import Synchronization
import UIKit
import os

/// Where the movement test keeps its record: one small file in the widgets' own folder, which no other program reads. The app itself
/// knows nothing of it, so the test needs no folder that both share.
enum WidgetTapStore {
    private static let record = Mutex<WidgetTapRecord?>(nil)
    private static let file = URL.applicationSupportDirectory.appending(path: "widget-movement-test.json")

    @discardableResult
    static func change(_ change: (inout WidgetTapRecord) -> Void) -> WidgetTapRecord {
        record.withLock { kept in
            var now = kept ?? read()
            change(&now)
            kept = now
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(now).write(to: file, options: .atomic)
            return now
        }
    }

    /// The first question of a process: what the one before left behind.
    private static func read() -> WidgetTapRecord {
        var record = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(WidgetTapRecord.self, from: $0) } ?? WidgetTapRecord()
        record.processStarted()
        return record
    }

    static func memory() -> WidgetTapRecord.Memory? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let now = Int(info.phys_footprint), left = Int(os_proc_available_memory())
        return .init(highest: max(now, Int(info.ledger_phys_footprint_peak)) / 1_048_576, limit: left > 0 ? (now + left) / 1_048_576 : nil)
    }

    static func conditions() -> WidgetTapRecord.Conditions {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return .init(reducesMotion: UIAccessibility.isReduceMotionEnabled, savesPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                     system: "\(version.majorVersion).\(version.minorVersion)")
    }
}
#endif
