#if ALBUMIST_OWNER
import Foundation
import MetricKit
import AlbumistEngine

/// When a crash was, in which build, of what kind and where in the program, out of what iOS tells after the next start; none of the texts it adds.
/// Only in Fuchs' own builds: for all others `docs/PRIVACY.md` says that no call stack is kept.
enum OwnerCrashes {
    static func told(_ payload: MXDiagnosticPayload) -> [EnergyMetricsLog.Crash] {
        (payload.crashDiagnostics ?? []).map { crash in
            EnergyMetricsLog.Crash(date: payload.timeStampEnd, build: crash.metaData.applicationBuildVersion,
                                   kind: EnergyMetricsLog.CrashKind.name(exceptionType: crash.exceptionType?.intValue, signal: crash.signal?.intValue),
                                   calls: CrashCalls.read(crash.callStackTree.jsonRepresentation()))
        }
    }
}
#endif
