import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Photos in their own light (HDR everywhere, E30-140, A194), read from the app's source (it does not build on Linux):
/// where a bright picture lies over the ordinary one, that it is asked for only there, and that nothing which leaves the
/// app, nor the film, gets one. The rules are `PhotoLightTests`; how it looks only an iPhone shows.
@Suite("Photos in their own light in the app (source)")
struct BrightPhotoSourceTests {
    static let folder = "App/Albumist/DesignSystem/PhotoLight"
    static let copies = "\(folder)/BrightCopies.swift"
    static let copy = "\(folder)/BrightCopy.swift"
    static let point = "\(folder)/BrightPoint.swift"
    /// The same picture, drawn by the graphics chip while the photo answers a tilt (A220).
    static let texture = "\(folder)/PhotoLightTexture.swift"

    static func code(_ path: String) throws -> String { AppSource.code(try AppSource.read(path)) }

    static func squeezed(_ text: some StringProtocol) -> String { String(text.filter { !$0.isWhitespace }) }

    static func appCode() throws -> [(path: String, code: String)] {
        try AppSource.swiftFiles(under: "App/Albumist").map { ($0, try code($0)) }
    }

    /// One place asks Photos for HDR and one shows it, and one draws what that one shows while the photo is tilted; everything else goes
    /// through them.
    @Test func oneDoorForBrightPictures() throws {
        for (path, code) in try Self.appCode() {
            for name in ["preferHDR", "targetHDRHeadroom", "isHighDynamicRange"] where code.contains(name) {
                #expect(path == Self.copies || (path == Self.texture && name == "isHighDynamicRange"), "\(path): \(name)")
            }
            for name in ["preferredDynamicRange", "contentsHeadroom", "toneMapMode"] where code.contains(name) {
                #expect(path == Self.texture, "\(path): \(name)")
            }
            #expect(!code.contains("allowedDynamicRange(") || [Self.copy, Self.point].contains(path), "\(path) sets a light of its own")
            #expect(!code.contains("exposureAdjust(") || path == Self.point, "\(path) has a colour brighter than white")
        }
    }

    /// The bright picture lies over a thumbnail, a cover, the photo view's still, the lifted photo and the journey's, nowhere else: the
    /// film, the passport's and the share picture draw ordinary ones.
    @Test func brightPicturesOnlyWherePhotosShow() throws {
        let used = Set(try Self.appCode().filter { !$0.path.hasPrefix(Self.folder) && $0.code.contains("BrightCopy(") }.map(\.path))
        #expect(used == ["App/Albumist/Views/AssetThumbnail.swift", "App/Albumist/DesignSystem/CoverPhoto.swift",
                         "App/Albumist/Views/Start/Stage/TravelStagePhotoView.swift", "App/Albumist/Views/Journey/TimeJourneyView.swift",
                         "App/Albumist/Views/PhotoViewer/ZoomablePhoto.swift", "App/Albumist/Views/Menus/PhotoMenuItems.swift"])
    }

    /// Only from what is on the iPhone, only a photo (a video's still has no light of its own), decoded off the main thread;
    /// an ordinary picture that came back is no bright one.
    @Test func askedOnlyOfTheIPhone() throws {
        let code = try Self.code(Self.copies)
        let load = try #require(AppSource.body(of: "nonisolated private static func handedOut(", in: code))
        #expect(load.contains("options.isNetworkAccessAllowed = false") && load.contains("options.preferHDR = true"))
        #expect(load.contains("$0.isHighDynamicRange ? .bright($0) : isPreview ? .unsure : .leftOut"), "a preview says nothing about the photo")
        #expect(load.contains("[PHImageResultIsInCloudKey, PHImageResultIsDegradedKey].contains"))
        let source = try #require(AppSource.body(of: "private func source(of id: AssetID)", in: code))
        #expect(source.contains("asset.value.mediaType == .image else { return nil }") && source.contains("modificationDate"))
        let picture = try #require(AppSource.body(of: "func picture(_ wish: Wish", in: code))
        // After the rest, in turn, and never one that is another picture than the one it lies over.
        let rest = try #require(picture.range(of: "Task.sleep(for: rest)")), asked = try #require(picture.range(of: "turns.run("))
        #expect(rest.lowerBound < asked.lowerBound)
        #expect(code.contains("case .unsure: break"), "a photo that was in iCloud stays ordinary until the next launch")
        #expect(picture.components(separatedBy: "return covers(picture, wish, shown) ? picture : nil").count == 3)
        #expect(code.contains("MemoryPressure.shared.register(") && code.contains("kept.totalCostLimit = Self.mostBytes"))
    }

    /// The photo's file is only the spare way (the rule: `KnownPhotoLight`): after Photos, switched in one place, only read, only
    /// from the iPhone, one at a time, decoded no larger than drawn. A file that could not be read says nothing.
    @Test func theFileIsOnlyTheSpareWay() throws {
        let code = Self.squeezed(try Self.code(Self.copies))
        #expect(code.contains("letreadsFile=readsFile&&Self.looksIntoFiles,way=known.way(to:source.version,readsFile:readsFile)"))
        #expect(code.contains("letanswer=awaithandedOut(asset,wish)guardreadsFile,case.leftOut=answer,!Task.isCancelledelse{returnanswer}"))
        #expect(code.contains("case.unread:return.unsure") && code.components(separatedBy: "PhotoFileLight.look(").count == 2)
        #expect(Self.squeezed(try Self.code(Self.copy)).contains("readsFile:PhotoLight.readsFile(at:place)"))
        let file = try Self.code("\(Self.folder)/PhotoFileLight.swift")
        #expect(file.contains("options.isNetworkAccessAllowed = false") && file.contains("TakeTurns(most: 1)"))
        let read = Self.squeezed(file)
        #expect(read.contains("guardPhotoLight.mayOpenFile(of:") && read.contains("size=PhotoLight.drawnSize(of:whole,at:target,fills:fills)"))
        #expect(read.contains("guardphoto.contentHeadroom>1else{return.ordinary}") && read.contains("format:.RGB10,colorSpace:colors)"))
        for never in ["PHAssetChangeRequest", "performChanges", "CGImageDestination", "Representation(of", "write(to"] {
            #expect(!file.contains(never), "the photo's file is only read")
        }
        for (path, code) in try Self.appCode() where code.contains("PhotoFileLight.") { #expect(path == Self.copies, "\(path)") }
    }

    /// Core Image draws with the graphics chip, which iOS refuses to an app just left; it does not say so, and the picture is mostly black
    /// (BEFUNDE Z661). Such a picture is never shown or kept: after every drawing the chip is asked whether it still worked.
    @Test func nothingDrawnInTheBackgroundLiesOnAPhoto() throws {
        let file = Self.squeezed(try Self.code("\(Self.folder)/PhotoFileLight.swift"))
        let drawn = try #require(file.range(of: ".createCGImage(")), asked = try #require(file.range(of: "guardPhotoLight.chipHasDrawnelse{return.refused}"))
        #expect(drawn.upperBound < asked.lowerBound)
        #expect(file[asked.upperBound...].hasPrefix("returndrawn.map"), "nothing is handed out before the chip was asked")
        let texture = Self.squeezed(try Self.code(Self.texture))
        let rendered = try #require(texture.range(of: ".render(small,toBitmap:"))
        let again = try #require(texture.range(of: "guardPhotoLight.chipHasDrawnelse{returnnil}"))
        #expect(rendered.upperBound < again.lowerBound)
        let copies = Self.squeezed(try Self.code(Self.copies))
        #expect(copies.contains("case.refused:return.refused"))
        // Nothing is remembered of such a photo, neither a picture nor "ordinary": it is asked for again.
        #expect(copies.contains("case.refused:tally.refused(kind)}"))
        for (path, code) in try Self.appCode() where code.contains("CIContext(") && !code.contains("chipHasDrawn") {
            #expect(!Self.squeezed(code).contains("expandToHDR"), "\(path) draws a photo's light and never asks the chip")
        }
    }

    /// Every store of pictures counts what a picture really takes: an HDR one can take eight bytes a pixel, and counted as
    /// four the store would hold twice its limit.
    @Test func picturesCountWithTheirRealBytes() throws {
        for path in [Self.copies, "App/Albumist/Views/ThumbnailCache.swift", "App/Albumist/Views/ThumbnailCache+Covers.swift"] {
            let code = Self.squeezed(try Self.code(path))
            #expect(code.contains("cost:picture.bytesInMemory)") || code.contains("cost:image.bytesInMemory)"), "\(path) guesses")
            #expect(!code.contains("image.scale*4"), "\(path) guesses")
        }
        let bytes = try #require(AppSource.body(of: "var bytesInMemory: Int", in: try Self.code("App/Albumist/Views/ThumbnailCache+Covers.swift")))
        #expect(bytes.contains("cgImage.bytesPerRow * cgImage.height"))
    }

    /// The picture keeps its level while it fades, touches and VoiceOver pass through it, and on a screen without HDR there
    /// is nothing at all.
    @Test func itFadesOverTheOrdinaryPicture() throws {
        let view = try #require(AppSource.body(of: "struct BrightCopy<Picture: View>: View", in: try Self.code(Self.copy)))
        #expect(Self.squeezed(view).contains("picture(shown.image).allowedDynamicRange(shown.light.dynamicRange).transition(.opacity)"))
        #expect(view.contains(".allowsHitTesting(false)") && view.contains(".accessibilityHidden(true)"))
        #expect(view.contains("if PhotoLightNow.shared.screenHeadroom > 1,"))
        #expect(view.contains("ordinary: ObjectIdentifier(ordinary), asks: asks)"), "a photo edited in Photos keeps its old light")
        #expect(Self.squeezed(view).contains("asks=isWanted&&size.width>=1&&size.height>=1&&PhotoLight.asksForHDR(at:place,"))
        let follow = try #require(AppSource.body(of: "private func follow(", in: view))
        #expect(follow.contains("guard !Task.isCancelled else { return }"), "a cell that moved on keeps the new one's light")
    }

    /// Each place that is more than a card or a tile says so.
    @Test func thePlacesSayWhereThePhotoShows() throws {
        for (path, place) in [
            ("App/Albumist/Views/ProposalViews.swift", ".environment(\\.photoPlace, .pageCover)"),
            ("App/Albumist/Map/World/PhotoStoryView.swift", ".environment(\\.photoPlace, .underWords)"),
            ("App/Albumist/Views/Start/Stage/TravelStagePhotoView.swift", "isWanted: stage.run == nil && !isAway)"),
            ("App/Albumist/Views/Start/Stage/TravelStagePhotoView.swift", "density: title.closer, place: .underWords,"),
            ("App/Albumist/Map/Earth/EarthCards.swift", ".environment(\\.photoPlace, showsWords ? .underWords : nil)"),
            ("App/Albumist/Views/PhotoGrid/PhotoGrid.swift", ".environment(\\.photoPlace, selecting ? .covered : nil)"),
            ("App/Albumist/Map/World/WorldMapSheet.swift", "photoPlace, offset == shown.count - 1 && ids.count > shown.count ? .covered : nil)"),
            ("App/Albumist/Map/World/WorldMapSheet.swift", ".environment(\\.photoPlace, .thumbnail(side: 56))"),
            ("App/Albumist/Map/World/WorldMapView.swift", ".environment(\\.photoPlace, .thumbnail(side: Double(side)))"),
            ("App/Albumist/Views/Show/SortingShowPieces.swift", ".environment(\\.photoPlace, .covered)"),
        ] {
            #expect(try Self.code(path).contains(place), "\(path): \(place)")
        }
        let viewer = Self.squeezed(try Self.code("App/Albumist/Views/PhotoViewer/ZoomablePhoto.swift"))
        let onlyThePageShown = "ifletimage,!isVideo{BrightCopy(id:id,ordinary:image,size:size,density:Self.density,place:.photoView,fits:true,"
            + "isWanted:isCurrent&&opening.isOpen)"
        #expect(viewer.contains(onlyThePageShown), "the pages beside it hold no second picture as large as the screen")
    }

    /// „Deine Zeitreise“ (A195) runs while the first analysis has the iPhone's hands full: only the front photo of the year that stands
    /// there, at a size that does not change with every picture; gone at iOS's memory warning; and nothing as large is kept for later.
    @Test func theJourneyShinesOnePhotoAtATime() throws {
        let view = try Self.code("App/Albumist/Views/Journey/TimeJourneyView.swift")
        #expect(view.contains("front: number == 0 ? photo.id : nil, stop: index,") && view.contains("isBright: index == show.shining,"))
        let light = Self.squeezed(try #require(AppSource.body(of: "private var light: some View", in: view)))
        #expect(light.contains("size:CGSize(width:card.width,height:card.height),density:closer,place:.journey,isWanted:card.isBright)"))
        let show = try Self.code("App/Albumist/Model/TimeJourneyShow.swift")
        #expect(show.contains("var shining: Int? { isShortOfMemory ? nil : moment.clock?.shining }"))
        #expect(show.contains(", owner: self) { $0.memoryRunsLow() }") && show.contains("func memoryRunsLow() { isShortOfMemory = true }"))
        #expect(try Self.code(Self.copies).contains("if kind.isKept { kept.setObject("))
        #expect(PhotoLightTally.Kind.allCases.filter(\.isKept) == [.cover, .thumbnail])
    }

    /// The head of the journey's line: nothing of it where nothing may be brighter than white.
    @Test func thePointKeepsToTheRules() throws {
        let point = try Self.code(Self.point)
        #expect(point.contains("if !isInverted, PhotoLightNow.shared.light(at: .journey, contrast: contrast) == .full {"))
        #expect(point.contains(".allowsHitTesting(false)") && point.contains(".accessibilityHidden(true)"))
        let used = try Self.appCode().filter { $0.code.contains("BrightPoint(") }.map(\.path)
        #expect(used == ["App/Albumist/Views/Journey/JourneyLightsView.swift"])
    }

    /// Words and "▶" on a photo that may be brighter than white: their darkening grows with it (`PhotoLight.veil`).
    @Test func darkeningsStandUpToTheLight() throws {
        let veil = try Self.code("App/Albumist/Views/Start/TravelHeroVeil.swift")
        #expect(veil.contains("PhotoLightNow.shared.light(at: .underWords, contrast: contrast)") && veil.contains(".black.opacity(light.veil($0.opacity))"))
        // The start page's stage works its shade out from the photo, and with its light once that is there.
        let stage = try Self.code("App/Albumist/Views/Start/Stage/TravelStagePhotoView.swift")
        #expect(stage.contains("TravelStageShade(photo.look, words: words, increased: increased, light: stage.light(of: photo))"))
        #expect(stage.contains("let isAway = flight.isPressed || flight.isBusy"), "the film begins with the ordinary picture")
        let story = try #require(AppSource.body(of: "private struct PhotoStoryVeil: View", in: try Self.code("App/Albumist/Map/World/PhotoStoryView.swift")))
        #expect(story.contains("let dark = light.veil(words), darkest = light.veil(edge)"))
        let strengths = story[(try #require(story.range(of: "VStack("))).lowerBound...]
        #expect(!strengths.contains("opacity(words") && !strengths.contains("opacity(edge)"), "the ordinary strength on a bright photo")
        let play = try #require(AppSource.body(of: "struct TripCoverPlay: View", in: try Self.code("App/Albumist/Views/TripPageBar.swift")))
        #expect(play.contains("Theme.OnPhoto.circle(on: PhotoLightNow.shared.light(at: .pageCover, contrast: contrast))"))
        // The signs on cards keep the ordinary circle: white on it is over 3:1 (a sign's need) on a softened photo too.
        let circle = try #require(try AppSource.read("App/Albumist/DesignSystem/Theme.swift").firstMatch(of: /circleStrength = ([\d.]+)/))
        let strength = try #require(Double(circle.output.1))
        let ground = Contrast.linear(Contrast.encoded(PhotoLight.softened.headroom) * (1 - strength))
        #expect(1.05 / (ground + 0.05) >= 3)
    }

    @Test func theReportTellsIt() throws {
        #expect(try Self.code("App/Albumist/Model/AppModel.swift").contains("lines += BrightCopies.shared.reportLines()"))
    }
}
