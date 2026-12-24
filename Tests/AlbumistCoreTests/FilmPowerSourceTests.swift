import Foundation
import Testing
import AlbumistTestSupport

/// In the Low Power Mode the whole trip film plays (Z570, Fuchs 24.12.2026: „Hä? Ich sehe einen alte Film Version?“).
@Suite struct FilmPowerSourceTests {
    @Test(arguments: ["Map/World/Film/Book/TravelBookPlayer.swift", "Map/World/Film/Book/TravelBookBeginning.swift",
                      "Map/World/Film/FilmSwingPictures.swift", "Views/Start/Stage/TravelStageFlight.swift"])
    func theWholeFilmPlaysInTheLowPowerMode(file: String) throws {
        let code = AppSource.code(try AppSource.read("App/Albumist/\(file)"))
        #expect(!code.contains("isLowPowerModeEnabled") && !code.contains("\"low power\""))
    }

    @Test func heatAndMemoryStillCount() throws {
        let book = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/Book/TravelBookPlayer.swift"))
        #expect(book.contains("FilmPower.albumObstacle(heat: ProcessInfo.processInfo.thermalState.rawValue, left: Int(os_proc_available_memory()))"))
        let swing = AppSource.code(try AppSource.read("App/Albumist/Map/World/Film/FilmSwingPictures.swift"))
        #expect(swing.contains("FilmPower.isCool(ProcessInfo.processInfo.thermalState.rawValue)"))
        // Listening to the user's own videos before the film stays off then.
        #expect(try AppSource.read("App/Albumist/Map/World/Film/Sound/FilmSoundListener.swift").contains("lowPower: process.isLowPowerModeEnabled"))
    }
}
