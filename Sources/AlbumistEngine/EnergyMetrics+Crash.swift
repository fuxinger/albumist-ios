import Foundation

extension EnergyMetricsLog {
    /// One crash as iOS told of it after the next start (`MXCrashDiagnostic`): when, which build, its kind and where in the program it was. After the
    /// crash of 28.12.2026 the report only said "crashes 1", and the way to the fault had to wait for the report TestFlight sent. Program places are
    /// numbers of Apple's or Albumist's own code, the same for every user; the texts iOS may add (why it ended, what an object said) are left out.
    /// Only Fuchs' own builds fill it (`OwnerCrashes`).
    public struct Crash: Codable, Sendable, Equatable {
        public var date: Date
        public var build: String?
        /// `CrashKind.name`.
        public var kind: String
        /// "Albumist+1311848": the program and how far into its code, as many as `CrashCalls.kept`, from the crash outwards.
        public var calls: [String]

        public init(date: Date, build: String?, kind: String, calls: [String]) {
            (self.date, self.build, self.kind, self.calls) = (date, build, kind, calls)
        }

        /// "crash 2026-12-28T18:23:24Z build 133 EXC_CRASH SIGABRT: libsystem_kernel.dylib+4300, …"
        var line: String {
            let when = ISO8601DateFormatter().string(from: date)
            return "crash \(when) build \(build ?? "?") \(kind): \(calls.isEmpty ? "no calls told" : calls.joined(separator: ", "))"
        }
    }

    /// So many crashes are kept, the newest.
    public static let keptCrashes = 3

    /// What iOS tells of again at each start is kept once.
    public mutating func add(_ crash: Crash) {
        let sorted = ((crashes ?? []).filter { $0 != crash } + [crash]).sorted { $0.date < $1.date }
        crashes = Array(sorted.suffix(Self.keptCrashes))
    }
}

/// The calls of the thread that crashed, out of `MXCallStackTree.jsonRepresentation()`.
public enum CrashCalls {
    public static let kept = 40

    private struct Tree: Decodable {
        var callStacks: [Stack]
    }

    private struct Stack: Decodable {
        var threadAttributed: Bool?
        var callStackRootFrames: [Frame]
    }

    private struct Frame: Decodable {
        var binaryName: String?
        var offsetIntoBinaryTextSegment: Int?
        var subFrames: [Frame]?
    }

    /// Empty when there is nothing to read, also for an endless recursion: more than about 250 calls are deeper than JSON can be read.
    public static func read(_ json: Data) -> [String] {
        guard let tree = try? JSONDecoder().decode(Tree.self, from: json) else { return [] }
        let stack = tree.callStacks.first { $0.threadAttributed == true } ?? tree.callStacks.first
        var calls: [String] = [], next = stack?.callStackRootFrames.first
        while let frame = next, calls.count < kept {
            calls.append("\(name(frame.binaryName))+\(frame.offsetIntoBinaryTextSegment ?? 0)")
            next = frame.subFrames?.first
        }
        return calls
    }

    /// The name of a program or library, never a path.
    private static func name(_ binary: String?) -> String {
        guard let name = binary?.split(separator: "/").last, !name.isEmpty else { return "?" }
        return String(name.prefix(60))
    }
}
