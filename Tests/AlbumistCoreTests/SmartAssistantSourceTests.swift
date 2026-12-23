import Foundation
import Testing
import AlbumistTestSupport

/// Whether Apple Intelligence is there takes the system seconds to say on a slow device, so the app asks off the main thread only
/// (Z399): a view that read it before the first answer asked on the main thread, at launch.
@Suite("Apple Intelligence is asked off the main thread")
struct SmartAssistantSourceTests {
    @Test func onlyTheBackgroundAsksTheSystem() throws {
        var asking: [String: Int] = [:]
        for path in AppSource.swiftFiles(under: "App/Albumist") {
            let count = AppSource.code(try AppSource.read(path)).ranges(of: "SystemLanguageModel").count
            if count > 0 { asking[path] = count }
        }
        let path = "App/Albumist/Platform/SmartAssistant.swift"
        #expect(asking == [path: 1])
        let code = AppSource.code(try AppSource.read(path)).filter { !$0.isWhitespace }
        #expect(code.contains("staticvarisAvailable:Bool{Answer.shared.isAvailable}"), "a read asks nobody")
        #expect(code.contains("DispatchQueue.global(qos:.utility).async{letavailable=askTheSystem()"))
        #expect(code.contains("privatestaticfuncaskTheSystem()->Bool{#ifcanImport(FoundationModels)ifcase.available=SystemLanguageModel"))
        #expect(code.ranges(of: "askTheSystem()").count == 2, "declared and called once")
        // The views change with the answer.
        #expect(code.contains("@MainActor@ObservablefileprivatefinalclassAnswer{"))
    }
}
