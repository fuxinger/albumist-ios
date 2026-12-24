import Foundation
import Metal
import os
import AlbumistMap

/// The app's memory as the system counts it against its limit (`phys_footprint`), in megabytes.
enum FilmMemory {
    static func megabytes() -> Int? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Int(info.phys_footprint / 1_048_576)
    }

    /// What iOS still gives the app; nil where it does not say (the simulator).
    static func left() -> Int? {
        let bytes = os_proc_available_memory()
        return bytes > 0 ? Int(bytes / 1_048_576) : nil
    }

    @MainActor private static let chip = MTLCreateSystemDefaultDevice()

    /// `graphics`: everything the app has on the graphics chip, Apple's map with it.
    @MainActor static func reading() -> FilmMemoryMeasurement.Reading? {
        megabytes().map { .init(whole: $0, graphics: chip.map { $0.currentAllocatedSize / 1_048_576 }, left: left()) }
    }
}
