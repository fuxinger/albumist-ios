import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

/// The way of the globe and the passport out of their tiles (A197, E30-145).
@Suite struct TileOpeningTests {
    /// The tiles as they lie on an iPhone 18 Pro and an iPhone SE, scrolled to the page's lower part.
    private static let screens: [(opening: TileOpening, globe: Bool)] = [(402.0, 874.0, true), (375, 667, false)].flatMap { width, height, isRound in
        let side = (width - 2 * 16 - 12) / 2, high = side * 176 / 179
        return [true, false].map { globe in
            let x = globe ? 16 : 16 + side + 12
            return (TileOpening(tile: .init(x: x, y: height * 0.42, width: side, height: high), screen: .init(width: width, height: height),
                                isRound: isRound), globe)
        }
    }

    private static let steps = (0...100).map { Double($0) / 100 }

    private static func earth(_ opening: TileOpening) -> (from: EarthView, to: EarthView) {
        let globe = TileGlobe(home: GeoCoordinate(latitude: 51, longitude: 10), trips: [GeoCoordinate(latitude: 36, longitude: 138)])
        let scale = opening.tile.width / 179, place = TileTable.globe(wide: false)
        let from = EarthView(middle: globe.middle, radius: place.radius * scale,
                             centre: .init(x: opening.tile.x + place.middle.x * scale, y: opening.tile.y + place.middle.y * scale))
        let to = EarthView(middle: GeoCoordinate(latitude: 44, longitude: 12), radius: opening.screen.height * 0.24,
                           centre: .init(x: opening.screen.width / 2, y: opening.screen.height * 0.4))
        return (from, to)
    }

    private static func book(_ opening: TileOpening) -> (cover: TileQuad, place: TileOpening.Rect) {
        (TileTable.cover(wide: false).scaled(by: opening.tile.width / 179).moved(byX: opening.tile.x, y: opening.tile.y),
         .init(x: opening.screen.width / 2 - 175, y: 118, width: 345, height: 483))
    }

    @Test func itBeginsAsTheTileAndEndsAsTheScreen() {
        for (opening, isGlobe) in Self.screens {
            let whole = TileOpening.Rect(x: 0, y: 0, width: opening.screen.width, height: opening.screen.height), corner = opening.isRound ? 55.0 : 0
            if isGlobe {
                let (from, to) = Self.earth(opening), start = opening.globe(0, from: from, to: to), end = opening.globe(1, from: from, to: to)
                #expect(start.view == from && start.picture == opening.tile && Self.near(start.window.rect, opening.tile))
                #expect(start.window.top == 22 && start.window.bottom == 0 && start.ground == 0 && start.small == 1)
                #expect(end.view == to && end.window == .init(rect: whole, top: corner, bottom: corner) && end.ground == 1 && end.small == 0)
            } else {
                let (cover, place) = Self.book(opening), start = opening.pass(0, cover: cover, place: place), end = opening.pass(1, cover: cover, place: place)
                #expect(Self.near(start.picture, opening.tile) && Self.near(start.window.rect, opening.tile) && start.ground == 0)
                // The drawn passport still lies there, the app's own is not seen yet.
                #expect(start.gone == 0 && start.book == 0)
                #expect(zip(start.cover.corners, cover.corners).allSatisfy { $0.distance(to: $1) < 1e-9 })
                #expect(end.window.rect == whole && end.ground == 1 && end.gone == 1 && end.book == 1)
                #expect(zip(end.cover.corners, place.corners).allSatisfy { $0.distance(to: $1) < 1e-9 })
            }
        }
    }

    /// Closed from so near that the earth is rolled out for Apple's map (E30-133), it is a ball again long before it is small, without a jolt.
    @Test func aRolledOutEarthIsRoundOnItsWay() {
        for (opening, isGlobe) in Self.screens where isGlobe {
            let from = Self.earth(opening).from
            var to = Self.earth(opening).to
            to.flat = 1
            let ways = (0...400).map { opening.globe(Double($0) / 400, from: from, to: to).view }
            #expect(ways.first?.flat == 0 && ways.last == to)
            #expect(ways.allSatisfy { $0.flat == 0 || $0.radius > (from.radius * to.radius).squareRoot() })
            #expect(zip(ways, ways.dropFirst()).allSatisfy { $0.flat <= $1.flat && $1.flat - $0.flat < 0.03 })
        }
    }

    /// The thing in the grown picture lies where the app draws it, all the way: nothing slides over the table.
    @Test func theThingStaysOnItsPicture() {
        for (opening, isGlobe) in Self.screens where isGlobe {
            let (from, to) = Self.earth(opening)
            for step in Self.steps {
                let now = opening.globe(step, from: from, to: to), size = now.picture.width / opening.tile.width
                let x = now.picture.x + (from.centre.x - opening.tile.x) * size, y = now.picture.y + (from.centre.y - opening.tile.y) * size
                #expect(abs(x - now.view.centre.x) < 1e-6 && abs(y - now.view.centre.y) < 1e-6 && abs(size * from.radius - now.view.radius) < 1e-6)
            }
        }
    }

    /// What is seen only grows on the way there, is never empty and never leaves the screen.
    @Test func theWindowOnlyGrows() {
        for (opening, isGlobe) in Self.screens {
            let windows = Self.steps.map { step -> TileOpening.Window in
                if isGlobe { let (from, to) = Self.earth(opening); return opening.globe(step, from: from, to: to).window }
                let (cover, place) = Self.book(opening)
                return opening.pass(step, cover: cover, place: place).window
            }
            for (before, after) in zip(windows, windows.dropFirst()) {
                #expect(after.rect.width >= before.rect.width - 1e-6 && after.rect.height >= before.rect.height - 1e-6)
            }
            for window in windows {
                #expect(window.rect.x >= 0 && window.rect.y >= 0 && window.rect.maxX <= opening.screen.width + 1e-6)
                #expect(window.rect.maxY <= opening.screen.height + 1e-6 && window.rect.width >= opening.tile.width - 1e-6)
            }
        }
    }

    /// The passport is at its place before its cover turns, and the app's book is whole before the drawn one goes.
    @Test func thePassportIsStraightBeforeItOpens() {
        for (opening, isGlobe) in Self.screens where !isGlobe {
            let (cover, place) = Self.book(opening)
            let atLid = opening.pass(TileOpening.lidStart, cover: cover, place: place)
            #expect(zip(atLid.cover.corners, place.corners).allSatisfy { $0.distance(to: $1) < 2 })
            #expect(TileOpening.lidStart + TileOpening.lidLength <= 1)
            for step in Self.steps {
                let now = opening.pass(step, cover: cover, place: place)
                #expect(now.gone == 0 || now.book == 1)
                #expect(now.cover.corners.allSatisfy { $0.x.isFinite && $0.y.isFinite })
            }
        }
    }

    /// The whole page with the book in it is laid so that the closed cover covers the drawn one, and lies as it is once it has its place.
    @Test func theBookLiesOnTheDrawnOne() {
        for (opening, isGlobe) in Self.screens where !isGlobe {
            let (cover, place) = Self.book(opening), view = TileOpening.Rect(x: 0, y: 110, width: opening.screen.width, height: 540)
            for step in Self.steps {
                let now = opening.pass(step, cover: cover, place: place), laid = now.corners(of: view, holding: place)
                #expect(laid.corners.allSatisfy { $0.x.isFinite && $0.y.isFinite })
                let way = laid.way(from: .init(width: view.width, height: view.height))
                for (corner, wanted) in zip(place.corners, now.cover.corners) {
                    #expect(way.point(corner.x - view.x, corner.y - view.y).distance(to: wanted) < 1e-6, "\(step)")
                }
            }
            let there = opening.pass(1, cover: cover, place: place).corners(of: view, holding: place)
            #expect(zip(there.corners, view.corners).allSatisfy { $0.distance(to: $1) < 1e-6 })
        }
    }

    @Test func aTileUnderABarDoesNotGrow() {
        var opening = Self.screens[0].opening
        #expect(opening.isInSight(top: 116, bottom: 83))
        opening.tile.y = 700
        #expect(!opening.isInSight(top: 116, bottom: 83))
        opening.tile.y = 60
        #expect(!opening.isInSight(top: 116, bottom: 83))
        opening.tile = .init(x: 16, y: 300, width: 0, height: 0)
        #expect(!opening.isInSight(top: 116, bottom: 83))
    }

    private static func near(_ a: TileOpening.Rect, _ b: TileOpening.Rect) -> Bool {
        abs(a.x - b.x) + abs(a.y - b.y) + abs(a.width - b.width) + abs(a.height - b.height) < 1e-6
    }
}
