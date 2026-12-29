import Foundation
import AlbumistCore

extension AddressSpace {
    /// The app's room for addresses now; some milliseconds for some thousand regions. Nil where the system does not answer.
    static func now() -> AddressSpace? {
        guard let room else { return nil }
        let regions = list(in: room)
        return regions.isEmpty ? nil : AddressSpace(regions, in: room)
    }

    /// Every region as the system lists them, in the order of their addresses.
    static func list() -> [Region] { room.map(list) ?? [] }

    /// Only the short answer about each region: the long one counts its pages, which takes many times as long.
    private static func list(in room: Range<UInt64>) -> [Region] {
        var regions: [Region] = []
        regions.reserveCapacity(8_192)
        var address = vm_address_t(room.lowerBound)
        while UInt64(address) < room.upperBound {
            var size = vm_size_t(0), depth = natural_t(0), info = vm_region_submap_short_info_data_64_t()
            var count = mach_msg_type_number_t(MemoryLayout<vm_region_submap_short_info_data_64_t>.size / MemoryLayout<natural_t>.size)
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    vm_region_recurse_64(mach_task_self_, &address, &size, &depth, $0, &count)
                }
            }
            // No region any more: the rest is free.
            guard result == KERN_SUCCESS, size > 0 else { break }
            regions.append(Region(start: UInt64(address), size: UInt64(size), tag: Int(info.user_tag)))
            let (next, isPast) = address.addingReportingOverflow(size)
            guard !isPast else { break }
            address = next
        }
        return regions
    }

    /// From the first to the last address this app can have.
    private static var room: Range<UInt64>? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard result == KERN_SUCCESS, info.min_address < info.max_address else { return nil }
        return UInt64(info.min_address)..<UInt64(info.max_address)
    }
}
