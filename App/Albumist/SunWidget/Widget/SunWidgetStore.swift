#if ALBUMIST_OWNER
import AlbumistSunWidget
import Foundation
import Synchronization
import os

/// The widget's side of the folder it shares with Albumist: the plan it reads, and its own record, which only it writes.
enum SunWidgetStore {
    static let folder = SunWidgetFolder.shared
    private static let record = Mutex<SunWidgetRecord?>(nil)

    @discardableResult
    static func change(_ change: (inout SunWidgetRecord) -> Void) -> SunWidgetRecord {
        record.withLock { kept in
            var now = kept ?? read()
            let before = now
            change(&now)
            // A widget is drawn from many pictures, and each says so: most change nothing.
            if kept == nil || now != before { folder?.write(now) }
            kept = now
            return now
        }
    }

    /// The first question of a process: what the one before left behind.
    private static func read() -> SunWidgetRecord {
        var record = folder?.readRecord() ?? SunWidgetRecord()
        record.processStarted()
        return record
    }

    static func memory() -> SunWidgetRecord.Memory? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let now = Int(info.phys_footprint), left = Int(os_proc_available_memory())
        return .init(highest: max(now, Int(info.ledger_phys_footprint_peak)) / 1_048_576, limit: left > 0 ? (now + left) / 1_048_576 : nil)
    }
}
#endif
