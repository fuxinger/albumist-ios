#if ALBUMIST_OWNER
import Foundation
import os
import AlbumistCore

extension OwnerMemory {
    /// What the iPhone says right now, in some milliseconds; nil: it did not answer.
    static func now() -> OwnerMemory? {
        glance().map { OwnerMemory(used: $0.used / 1_048_576, left: FilmMemory.left(), space: AddressSpace.now()) }
    }

    /// Only the two sums, in microseconds.
    static func glance() -> Glance? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Glance(used: Int(info.phys_footprint), addresses: Int(info.virtual_size)) : nil
    }

    /// The self-test needs a fresh start of the app first: little is left, or the own landscape was open since the last one. Its page takes about 1,800 MB
    /// of addresses that only a new start gives back (Mac run 52369436314), about a quarter of what an iPhone gives an app; WebKit was there when Build 133
    /// crashed.
    @MainActor static func needsNewStart() -> Bool {
        guard OwnWorld.opened == 0 else { return true }
        guard now()?.isShort == true else { return false }
        relieve()
        return now()?.isShort == true
    }

    /// malloc gives back what it keeps for later.
    static func relieve() { malloc_zone_pressure_relief(nil, 0) }
}

extension OwnerMemoryWatch {
    /// Why what runs has to leave out the rest now; nil: it goes on.
    func halts() -> OwnerStop.Reason? {
        if isShort() { return .room }
        return [.serious, .critical].contains(ProcessInfo.processInfo.thermalState) ? .heat : nil
    }

    /// The one of the app: everything the big self-test does tells it what it does, and what it kept is there after a crash.
    static let shared = {
        let key = "ownerCheck.memory", defaults = UserDefaults.standard
        let watch = OwnerMemoryWatch(defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(OwnerMemoryLog.self, from: $0) } ?? .init(),
                                     launched: Date(), build: AppInfo.version, read: { OwnerMemory.now() }, glance: { OwnerMemory.glance() },
                                     relieve: { OwnerMemory.relieve() },
                                     keep: { UserDefaults.standard.set(try? JSONEncoder().encode($0), forKey: key) })
        Task { @MainActor in MemoryPressure.shared.register("big self-test", owner: watch) { $0.warned() } }
        return watch
    }()
}
#endif
