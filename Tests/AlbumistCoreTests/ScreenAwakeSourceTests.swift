import Foundation
import Testing
import AlbumistTestSupport

/// Both films keep the screen on while they play, and only then (finding Z628): with "Automatische Sperre" at 30 seconds or a minute it went
/// dark in the middle of a film. No simulator locks itself, so nothing but the code can say it before an iPhone does; the count of the holds
/// is an app test (`ScreenAwakeAppTests`).
@Suite struct ScreenAwakeSourceTests {
    private static let film = "App/Albumist/Map/World/Film/"

    private static func code(_ file: String) throws -> String { AppSource.code(try AppSource.read(file)) }

    @Test(arguments: [("TripFlightView.swift", "FilmPlayer.swift"), ("CityDayFilmView.swift", "CityDayPlayer.swift")])
    func aFilmKeepsTheScreenOnWhileItRuns(view: String, player: String) throws {
        let view = try Self.code(Self.film + view)
        #expect(view.contains(".keepsScreenAwake(while: player.map { $0.isRunning && !$0.isFinished } ?? false)"))
        // Behind another app it stands still, so the screen is let go.
        #expect(view.contains("scenePhase != .active") && view.contains("player.pause()") || view.contains("player?.pause()"))
        let player = try Self.code(Self.film + player)
        #expect(player.contains("private(set) var isRunning = true") && player.contains("private(set) var isFinished = false"))
        for (part, says) in [("func pause(", "isRunning = false"), ("func resume(", "isRunning = true"), ("private func finish(", "isFinished = true")] {
            #expect(try #require(AppSource.body(of: part, in: player)).contains(says), "\(part)")
        }
    }

    /// One place alone tells iOS: else the end of one would let the screen go dark over another.
    @Test func onePlaceTellsIOS() throws {
        let files = try AppSource.swiftFiles(under: "App/Albumist").filter { try Self.code($0).contains("isIdleTimerDisabled") }
        #expect(files == ["App/Albumist/Platform/ScreenAwake.swift"])
        let holds = try Self.code("App/Albumist/Platform/ScreenAwake.swift")
        let modifier = try #require(AppSource.body(of: "struct KeepsScreenAwake: ViewModifier", in: holds))
        #expect(modifier.contains(".onChange(of: plays, initial: true)") && modifier.contains(".onDisappear { hold.isOn = false }"))
        let plan = try Self.code("App/Albumist/Platform/ExecutionGuard.swift")
        #expect(plan.contains("screen.isOn = true") && plan.contains("screen.isOn = false"))
    }
}
