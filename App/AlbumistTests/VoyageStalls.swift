#if ALBUMIST_OWNER
import Darwin
import Foundation
import QuartzCore
@testable import Albumist

/// Says where the main thread is while it does not answer, and what works meanwhile, in the log of a Mac proof (A299, run 53010225853: the page
/// stood for up to 8.3 s and nothing said why). It reads the threads as the app's own watch does (`MainThreadWatch.readThreads`), which runs only
/// in the UI runs.
final class VoyageStalls: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: Double?
    private var isOver = false
    private var told = 0
    private var longest = 0.0
    private var all = 0.0

    @MainActor
    init() {
        if MainThreadWatch.shared.mainPort == 0 { MainThreadWatch.shared.mainPort = mach_thread_self() }
        let thread = Thread { [self] in watch() }
        thread.name = "voyage stalls"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func ends() {
        let line = held { () -> String in
            isOver = true
            return "main thread: stood \(Self.short(all)) s in all, longest \(Self.short(longest)) s"
        }
        print("VOYAGE_FACT \(line)")
    }

    private func held<Value>(_ work: () -> Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        return work()
    }

    private func watch() {
        var next = 0.0
        while !held({ isOver }) {
            Thread.sleep(forTimeInterval: 0.05)
            let now = CACurrentMediaTime()
            let waited = held { () -> Double? in
                if let asked { return now - asked }
                asked = now
                return nil
            }
            guard let waited else {
                next = 0.8
                DispatchQueue.main.async { [self] in answered() }
                continue
            }
            guard waited >= next, told < 40 else { continue }
            told += 1
            next = waited + 2.5
            tell(waited)
        }
    }

    private func answered() {
        held {
            let waited = asked.map { CACurrentMediaTime() - $0 } ?? 0
            asked = nil
            if waited > 0.25 { (longest, all) = (max(longest, waited), all + waited) }
        }
    }

    private func tell(_ waited: Double) {
        let threads = MainThreadWatch.shared.readThreads()
        guard let main = threads.first, main.isMain else { return }
        let names = Self.names(main.addresses), own = names.enumerated().filter { $0.offset >= 12 && $0.element.hasPrefix("Albumist") }.map(\.element)
        let stack = names.prefix(12).joined(separator: " | "), above = own.prefix(10).joined(separator: " | ")
        print("VOYAGE_FACT main thread stands for \(Self.short(waited)) s: \(stack) … \(above)")
        for other in threads.dropFirst().sorted(by: { $0.cpuPercent > $1.cpuPercent }).prefix(3) where other.cpuPercent > 5 {
            print("VOYAGE_FACT   meanwhile \(other.name.isEmpty ? "-" : other.name) \(Int(other.cpuPercent)) %: "
                + Self.names(other.addresses).prefix(9).joined(separator: " | "))
        }
    }

    private static func names(_ addresses: [UInt]) -> [String] {
        addresses.enumerated().map { String(MainThreadWatch.symbol($0.element, isReturnAddress: $0.offset > 0).prefix(110)) }
    }

    private static func short(_ seconds: Double) -> String { String(format: "%.1f", seconds) }
}
#endif
