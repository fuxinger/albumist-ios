#if ALBUMIST_OWNER
import Foundation
import os
import AlbumistCore

extension OwnerMemory {
    /// What the iPhone says right now; nil: it did not answer.
    static func now() -> OwnerMemory? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        return OwnerMemory(used: Int(info.phys_footprint / 1_048_576), left: FilmMemory.left(), addresses: Int(info.virtual_size / 1_048_576),
                           hasRoom: isFree(room * 1_048_576))
    }

    /// Whether one piece of so many addresses is free: taken for a moment and given back, never written to, so it costs no memory.
    private static func isFree(_ bytes: Int) -> Bool {
        var address = vm_address_t()
        guard vm_allocate(mach_task_self_, &address, vm_size_t(bytes), VM_FLAGS_ANYWHERE) == KERN_SUCCESS else { return false }
        vm_deallocate(mach_task_self_, address, vm_size_t(bytes))
        return true
    }
}

extension OwnerMemoryWatch {
    /// The one of the app: everything the big self-test does tells it what it does, and what it kept is there after a crash.
    static let shared = {
        let key = "ownerCheck.memory", defaults = UserDefaults.standard
        let watch = OwnerMemoryWatch(defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(OwnerMemoryLog.self, from: $0) } ?? .init(),
                                     launched: Date(), build: AppInfo.version, read: { OwnerMemory.now() },
                                     keep: { UserDefaults.standard.set(try? JSONEncoder().encode($0), forKey: key) })
        Task { @MainActor in MemoryPressure.shared.register("big self-test", owner: watch) { $0.warned() } }
        return watch
    }()
}
#endif
