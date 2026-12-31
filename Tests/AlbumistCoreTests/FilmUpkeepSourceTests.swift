import Foundation
import Testing
import AlbumistTestSupport

/// What a film gives back and asks again (checks of 28.12.2026, `film.md`, `ton.md`, `startseite.md`): the app does not build on Linux, so
/// its code is read.
@Suite("Film: what it gives back and asks again")
struct FilmUpkeepSourceTests {
    private static let film = "App/Albumist/Map/World/Film/"

    private static func body(_ declaration: String, _ file: String) throws -> String {
        try #require(AppSource.body(of: declaration, in: AppSource.code(try AppSource.read(file))), "\(file): \(declaration)")
    }

    /// Z616: Photos may never answer for a portrait photo. That held the one place all pictures of a film are made in, until the next launch.
    @Test func noPhotoHoldsTheFilmsPicturesForGood() throws {
        let fetch = try Self.body("private nonisolated static func fetchLocalAssetData(", Self.film + "FilmDepthExtractor.swift")
        for part in ["answer.limit(.seconds(", "guard answer.begin(continuation) else { return }", "onCancel:", "answer.cancel()"] {
            #expect(fetch.contains(part), "\(part)")
        }
        // Every question to Photos in the film's folder has a limit.
        for file in AppSource.swiftFiles(under: "App/Albumist/Map/World/Film") {
            let code = AppSource.code(try AppSource.read(file))
            guard code.contains("PHImageManager.default().request") else { continue }
            #expect(code.contains(".limit(") || code.contains("PhotosDeadline") || code.contains("withinSeconds"), "\(file) waits for Photos without a limit")
        }
    }

    /// Z617: an iPhone that got hot or short of memory during the film gets no album at its end either (E30-154).
    @Test func theAlbumAtTheEndAsksOnceMore() throws {
        let prepare = try Self.body("func prepare(favourite", Self.film + "Book/TravelBookFarewellPlayer.swift")
        let asked = try #require(prepare.range(of: "if let obstacle = TravelBookPlayer.obstacle { return problem = obstacle }"))
        let loads = try #require(prepare.range(of: "task = Task"))
        #expect(asked.lowerBound < loads.lowerBound)
    }

    /// Z618: closed by a notification, Siri or VoiceOver's gesture, a film kept up to 240 MB of the ground. "Nochmal" keeps it, and a film
    /// that closes late never takes the next one's.
    @Test func whateverClosesAFilmGivesTheGroundBack() throws {
        let file = Self.film + "TripFlightView.swift", code = AppSource.code(try AppSource.read(file))
        #expect(code.contains("leave()"))
        let leave = try Self.body("private func leave()", file)
        #expect(leave.contains("let ended = film") && leave.contains("guard playsAgain else { return letGo() }"))
        // After "Nochmal" once more, for a film that is closed while no other one plays (Z793).
        #expect(leave.contains("if !AppStateReporter.shared.states.showsAFilm { letGo() }"))
        let letGo = try #require(AppSource.body(of: ["private func leave()", "func letGo()"], in: code))
        #expect(letGo.contains("FilmWarmMapPool.shared.purge()")
            && letGo.contains("if ended == FilmSnapshotGround.shared.film { FilmSnapshotGround.shared.rest() }"))
        #expect(try Self.body("private func again()", file).contains("playsAgain = true"))
        #expect(try Self.body("func take(_ shots: [FilmGroundShot]", Self.film + "FilmSnapshotGround.swift").contains("film += 1"))
        let ground = Self.film + "FilmSnapshotGround.swift", room = try Self.body("func makeRoom()", ground)
        #expect(room.contains("guard !pictures.isEmpty else { return }"), "a warning in the first second took the whole film its ground: \(room)")
        // Closed in mid-flight it unpacks nothing more, not even for that warning, until the next film begins (Z823).
        #expect(try Self.body("func rest()", ground).contains("rests = true"))
        #expect(try Self.body("func take(_ shots: [FilmGroundShot]", ground).contains("rests = false"))
        #expect(try Self.body("func follow(_ time: Double)", ground).contains("guard !shots.isEmpty, !rests else { return }"))
    }

    /// Z623: iOS tells an app in the background nothing of music that begins or ends, so it is asked at the start, when the film goes on and
    /// when its sound is turned on.
    @Test func theFilmLooksForOtherMusicWheneverItGoesOn() throws {
        let file = Self.film + "Sound/FilmSoundPlayer.swift"
        for place in ["func toggle()", "private func stand(", "private func observe()"] {
            #expect(try Self.body(place, file).contains("askForOthers()"), "\(place)")
        }
        let ask = try Self.body("private func askForOthers()", file)
        #expect(ask.contains("happened(.otherMusic(plays: AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint))"))
        #expect(ask.contains("if othersPlay { band = 0 }"), "not a moment of both")
        #expect(try Self.body("private func listen(_ trip", file).contains("guard isOn else {"), "it listens on with the sound off")
    }

    /// Z615: no sharp photo at the first look (in iCloud) left the start page's stage a plain colour until the next launch.
    @Test func theStageAsksAgainWhereItFoundNoPhoto() throws {
        let load = try Self.body("func load(_ wanted: Wanted, moves: Bool)", "App/Albumist/Views/Start/Stage/TravelStageState.swift")
        let none = try #require(load.components(separatedBy: "case .none(let colors):").last?.components(separatedBy: "case .silent").first)
        #expect(none.contains("made = nil"), "\(none)")
        let view = AppSource.code(try AppSource.read("App/Albumist/Views/Start/Stage/TravelStageView.swift"))
        #expect(view.contains(".onChange(of: BackOnScreen.shared.times) {") && view.contains("if stage.hasOnlyColours {"))
    }

    /// Z620: „Zeitreise ansehen“ asked a kept answer whether a photo is in „Ausgeblendet“, and one hidden just now came as large as the screen.
    @Test func aPhotoHiddenJustNowIsNotInTheJourney() throws {
        let assets = "App/Albumist/Views/ThumbnailCache+Assets.swift"
        #expect(try Self.body("func isInSight(_ id: AssetID)", assets).contains("await isKnownInSight(id) ?? false"))
        let known = try Self.body("func isKnownInSight(_ id: AssetID)", assets)
        #expect(known.contains("await lookUpAsset(id, anew: true)") && known.contains("!asset.value.isHidden"))
        let lookUp = try Self.body("func lookUpAsset(_ id: AssetID, anew: Bool = false)", "App/Albumist/Views/ThumbnailCache.swift")
        let forgets = try #require(lookUp.range(of: "if anew { assets.removeObject(forKey:"))
        #expect(try forgets.lowerBound < #require(lookUp.range(of: "assets.object(forKey:")).lowerBound)
    }
}
