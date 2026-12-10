// The app's threads as Mach ports, for the hang watch's readings of every thread (Z158).
// Only Darwin, and with @preconcurrency (as in PrototypeMemory.swift): `mach_task_self_` is a C global variable, and
// Swift 6 rejects a reference to one as shared mutable state unless its module comes in through a @preconcurrency
// import. Foundation or UIKit here would bring Darwin in a second time without it, so this file imports nothing else.
@preconcurrency import Darwin

#if DEBUG
/// Used by `MainThreadWatch+Threads.swift`. Each port is a send right of this task: `release` gives them back.
enum ThreadPorts {
    /// Every thread of the app now; empty when the kernel does not answer.
    static func all() -> [thread_act_t] {
        var list: thread_act_array_t?
        var count: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return [] }
        let ports = Array(UnsafeBufferPointer(start: list, count: Int(count)))
        vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: list)), vm_size_t(Int(count) * MemoryLayout<thread_act_t>.stride))
        return ports
    }

    static func release(_ ports: [thread_act_t]) {
        for port in ports { mach_port_deallocate(mach_task_self_, port) }
    }
}
#endif
