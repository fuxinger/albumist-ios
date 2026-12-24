import Foundation
import Testing
import UIKit
import AlbumistCore
@testable import Albumist

/// Vision holds the thread it is asked on, and Swift's tasks share only as many as there are cores. Asked for more photos at once than that,
/// as the start page does while its text size changes, all of Albumist stood still for good (UI run 51527758400, 24.12.2026): the
/// accessibility audit waited 90 s for every element of the page.
@MainActor
@Suite("Faces in the start page's photo", .timeLimit(.minutes(3)))
struct TravelStageFacesTests {
    private static func photo(_ hue: Double) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 900, height: 1200), format: format).image { context in
            UIColor(hue: hue, saturation: 0.6, brightness: 0.8, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 900, height: 1200))
            UIColor.white.setFill()
            for x in 0..<9 { context.fill(CGRect(x: x * 100, y: x * 130, width: 60, height: 90)) }
        }
    }

    @Test func morePhotosAtOnceThanThreadsHoldNothingUp() async {
        let asked = ProcessInfo.processInfo.activeProcessorCount + 3, start = ContinuousClock.now
        // A clock on the shared threads: how late it wakes up while Vision works.
        let clock = Task.detached(priority: .userInitiated) {
            var latest = Duration.zero
            while !Task.isCancelled {
                let due = ContinuousClock.now + .milliseconds(50)
                try? await Task.sleep(until: due, clock: .continuous)
                latest = max(latest, ContinuousClock.now - due)
            }
            return latest
        }
        let answers = await withTaskGroup(of: Bool.self) { group in
            for index in 0..<asked {
                let photo = Self.photo(Double(index) / Double(asked))
                group.addTask(priority: .userInitiated) { await TravelStageFaces.found(in: photo) != nil }
            }
            var answers = 0
            for await isAnswered in group where isAnswered { answers += 1 }
            return answers
        }
        let took = ContinuousClock.now - start
        clock.cancel()
        let late = await clock.value
        print("SCREEN_STAGE_FACES asked=\(asked) answered=\(answers) ms=\(Int(took / .milliseconds(1))) clock_late_ms=\(Int(late / .milliseconds(1)))")
        #expect(answers == asked)
        #expect(late < .seconds(5), "the shared threads were held: \(late)")
    }

    /// The page asked again at another size: the question it left is not worked on.
    @Test func aQuestionThatWasLeftHasNoAnswer() async {
        let photo = Self.photo(0.5)
        let left = Task { () -> Bool in
            withUnsafeCurrentTask { $0?.cancel() }
            return await TravelStageFaces.found(in: photo) == nil
        }
        #expect(await left.value)
        #expect(await TravelStageFaces.found(in: photo) == [], "no face in it")
    }
}
