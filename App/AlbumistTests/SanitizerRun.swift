import Foundation

/// Whether these tests run under Thread Sanitizer (`sanitize.yml` hands them its options), where everything takes a multiple of the time and
/// only races between threads are looked for. Left out there are tests that only draw one page after the other on the main thread, and
/// whole passes over again; each of them runs twice a night without it (BEFUNDE Z757).
enum SanitizerRun {
    static var isOn: Bool { ProcessInfo.processInfo.environment["TSAN_OPTIONS"] != nil }
}
