import Foundation

extension TravelBookCountry {
    /// Everything that stands in the country, `land` seconds after it began to rise (at the draft's pace). `turn`: the camera's, the photos
    /// look after it. `gone`: 1 while things stand, 0 once they have sunk back. `falls`: 1 in the opening, where the letters lie down and the
    /// photos fly up out of the picture before the dive. `risen`: how much of its height the paper has at x by now.
    func draws(_ land: Double, turn: Double, gone: Double, falls: Double, risen: (Double) -> Double) -> [TravelBookDraw] {
        func ground(_ x: Double, _ z: Double) -> Double { relief.height(x: x, z: z) * risen(x) }
        var made: [TravelBookDraw] = []
        func add(_ shape: TravelBookMesh.Shape, _ items: [TravelBookItem], _ picture: TravelBookPicture? = nil) {
            if !items.isEmpty { made.append(TravelBookDraw(.shape(shape), items, picture: picture)) }
        }
        let homes = houses.compactMap { house -> (TravelBookItem, TravelBookItem)? in
            let up = TravelBook.spring((land - house.delay) * 0.85) * gone
            guard up > 0.004 else { return nil }
            let y = ground(house.x, house.z) - 1.2, high = house.high * up
            func part(_ y: Double, _ size: Vector3, _ colour: SIMD3<Float>) -> TravelBookItem {
                TravelBookItem(.thing(at: Vector3(x: house.x, y: y, z: house.z), turn: house.turn, scale: size), .paper, colour: colour)
            }
            return (part(y + high / 2, Vector3(x: house.wide, y: high, z: house.deep), house.wall),
                    part(y + high, Vector3(x: house.wide * 1.1, y: 6.5 * up, z: house.deep * 1.1), house.roof))
        }
        add(.box, homes.map(\.0))
        add(.roof, homes.map(\.1))
        let north = Self.isNorth(latitude)
        add(north ? .cone : .ball, trees.compactMap { tree in
            let up = TravelBook.spring((land - tree.delay) * 0.95) * gone
            guard up > 0.01 else { return nil }
            let wide = tree.wide * min(up, 1), base = ground(tree.x, tree.z) - 0.6
            return TravelBookItem(.thing(at: Vector3(x: tree.x, y: north ? base : base + tree.high * up, z: tree.z),
                                         scale: Vector3(x: wide, y: tree.high * up, z: wide)), .paper, colour: tree.colour, rough: 0.95)
        })
        let photos = prints.compactMap { photo($0, land: land, turn: turn, falls: falls, ground: ground) }
        add(.box, photos.map(\.rim))
        add(.picture, photos.map(\.face), .prints)
        add(.picture, letters.flatMap { letter($0, land: land, risen: risen) }, .letters)
        add(.ball, clouds.flatMap { cloud -> [TravelBookItem] in
            let up = TravelBook.smooth(cloud.delay, cloud.delay + 1.2, land) * (1 - TravelBook.smooth(6.7, 7.3, land)) * (falls > 0 ? 1 : gone)
            guard up > 0.004 else { return [] }
            return cloud.puffs.map { puff in
                TravelBookItem(.thing(at: Vector3(x: cloud.x + (land - 2.3) * 7 + puff.x * up, y: cloud.y + puff.y * up, z: cloud.z + puff.z * up),
                                      scale: Vector3(x: puff.w * 1.15, y: puff.w * 0.8, z: puff.w) * up), .paper, shines: 0.33, rough: 1)
            }
        })
        return made
    }

    private func photo(_ print: Print, land: Double, turn: Double, falls: Double,
                       ground: (Double, Double) -> Double) -> (rim: TravelBookItem, face: TravelBookItem)? {
        let folds = 3.9 + print.delay * 0.4
        let up = TravelBook.spring((land - print.delay) * 0.72) * (falls > 0 ? 1 : 1 - TravelBook.smooth(folds, folds + 0.7, land))
        let away = falls * max(0, (land - 6.42 - (print.delay - 1.5) * 0.117) / 0.75)
        guard up > 0.004, away < 2.2 else { return nil }
        let at = Vector3(x: print.x + away * away * 46, y: ground(print.x, print.z) + 0.5 + away * away * 380, z: print.z)
        let tip = -(1 - up) * .pi / 2 - 0.10 * up - away * 0.5, side = turn * .pi / 180 * 0.75 + away * 0.35, roll = -away * 0.5
        let rim = print.high + Self.printRim
        func part(_ size: Vector3, before: Double) -> TravelBookMatrix {
            let turned = TravelBookMatrix.thing(at: Vector3(x: 0, y: 0, z: 0), tip: tip, turn: side, roll: roll)
            let middle = turned * SIMD4(0, Float(rim / 2), Float(before), 1)
            return .thing(at: at + Vector3(x: Double(middle.x), y: Double(middle.y), z: Double(middle.z)), tip: tip, turn: side, roll: roll, scale: size)
        }
        return (TravelBookItem(part(Vector3(x: print.wide + Self.printRim, y: rim, z: 0.8), before: 0), .paper, colour: [0.95, 0.92, 0.84],
                               shines: 0.16, rough: 0.7),
                TravelBookItem(part(Vector3(x: print.wide, y: print.high, z: 1), before: 0.6), .print, shines: 0.32, rough: 0.4, part: print.part))
    }

    /// White paper letters and the paper country, snow or a desert are one light on the other, 1.5 to 2.4 : 1 (A229); there the letters are dark
    /// as the words on the album's pages. Large words need 3 : 1.
    /// - Returns: whether the ground around the feet of `letters` and behind them is light once the evening sun lies on it. Without a picture
    ///   it is the album's own light paper.
    static func isLight(under letters: [Letter], ground: TravelBookGround?) -> Bool {
        guard let ground, !letters.isEmpty else { return true }
        let light = letters.reduce(0) { sum, letter in
            // The reader sees a letter before the ground at its foot, and its upper end before what lies farther back.
            sum + [0, 0.6 * letter.size].reduce(0) { $0 + ground.luminance(x: letter.x - sin(wordTurn) * $1, z: letter.z - cos(wordTurn) * $1) } / 2
        }
        return seen(light / Double(letters.count), lit: groundLit) > lightFrom
    }

    /// The light on flat ground, and on the letters' fronts, which stand with their back to the sun (`TravelBookSun`, the shader's `lit`).
    static let groundLit = 1.35, frontLit = 0.53
    /// From here on the dark letters stand out more than the white ones; both have 3 : 1 on it.
    static let lightFrom = 0.205
    static let darkPaper: SIMD3<Float> = [0.045, 0.028, 0.016]
    static let whitePaper: SIMD3<Float> = [1, 0.93, 0.80]

    /// How light a surface is on the screen, after the shader's last step (`onScreen`).
    static func seen(_ luminance: Double, lit: Double) -> Double { 1 - exp(-luminance * lit) }

    /// A letter: some layers of paper one behind the other, the front one light, or dark on light ground.
    private func letter(_ letter: Letter, land: Double, risen: (Double) -> Double) -> [TravelBookItem] {
        let lies = 5.75 + (letter.delay - 3.15) * 0.45
        let up = TravelBook.spring((land - letter.delay) * 0.78) * (1 - TravelBook.smooth(lies, lies + 0.6, land))
        guard up > 0.004 else { return [] }
        let form = letter.letter, size = letter.size, tip = -(1 - up) * .pi / 2 - 0.06 * up, foot = letter.foot * risen(letter.x) - 1
        let turned = TravelBookMatrix.thing(at: Vector3(x: 0, y: 0, z: 0), tip: tip, turn: Self.wordTurn)
        return (0..<letter.layers).map { layer in
            let front = layer == letter.layers - 1
            let middle = turned * SIMD4(0, Float((form.tall / 2 - form.foot) * size), Float(Double(layer) * size * 0.016), 1)
            return TravelBookItem(.thing(at: Vector3(x: letter.x + Double(middle.x), y: foot + Double(middle.y), z: letter.z + Double(middle.z)), tip: tip,
                                         turn: Self.wordTurn, scale: Vector3(x: form.wide * size, y: form.tall * size, z: 1)),
                                  .letter, colour: !front ? [0.47, 0.33, 0.17] : lettersAreDark ? Self.darkPaper : Self.whitePaper,
                                  shines: !front ? 0.16 : lettersAreDark ? 0 : 0.95, rough: front && lettersAreDark ? 1 : 0.8, part: form.part)
        }
    }
}
