import Foundation
@testable import AlbumistVoyage

/// Drawn photos for the tests of „Eine Reise durch deine Reisen“ (A299): what the app finds in a photo, without one.
enum VoyageScenes {
    enum Kind: String, CaseIterable, Sendable {
        /// The sea under the sky; a rock in the middle of it; the roofs of a town with its towers; someone large in the middle; nothing was found.
        case sea, rock, town, portrait, nothing
    }

    /// iPhone 18 Pro, iPhone SE, and the largest text, which leaves the thread little room.
    static let pro = VoyagePlan(VoyageScreen(size: CGSize(width: 402, height: 874), top: 116, foot: 34), letters: 92)
    static let small = VoyagePlan(VoyageScreen(size: CGSize(width: 375, height: 667), top: 74), letters: 80)
    static let largest = VoyagePlan(VoyageScreen(size: CGSize(width: 402, height: 874), top: 116, foot: 34), letters: 104, isLarge: true)
    static let face = SIMD4(0.42, 0.33, 0.16, 0.10)

    /// What stands in front there, in shares of the photo.
    static func isInFront(_ kind: Kind, _ x: Double, _ y: Double) -> Bool {
        switch kind {
        case .sea, .nothing: false
        case .rock: y < 0.72 && y > 0.40 + 0.9 * pow(abs(x - 0.5), 1.4) && abs(x - 0.5) < 0.24
        case .town: y > 0.50 + 0.04 * sin(x * 9) || abs(x - 0.3) < 0.05 && y > 0.36 || abs(x - 0.72) < 0.07 && y > 0.42
        case .portrait: hypot((x - 0.5) / 0.12, (y - 0.38) / 0.075) < 1 || y > 0.45 && abs(x - 0.5) < min(0.28, 0.1 + (y - 0.45) * 1.6)
        }
    }

    static func front(_ kind: Kind, columns: Int = 201, rows: Int = 437) -> VoyageFront.Full? {
        guard kind != .sea, kind != .nothing else { return nil }
        let part = (0..<columns * rows).map { index in
            isInFront(kind, (Double(index % columns) + 0.5) / Double(columns), (Double(index / columns) + 0.5) / Double(rows)) ? UInt8(255) : 0
        }
        return VoyageFront.Full(columns: columns, rows: rows, part: part, isGround: kind == .town)
    }

    static func view(_ kind: Kind, in plan: VoyagePlan) -> VoyagePath.View {
        let found = VoyageFound(faces: kind == .portrait ? [face] : [], front: front(kind)), level = kind == .town ? 0.5 : 0.47
        let line = kind == .nothing || kind == .portrait ? [] : Array(repeating: level, count: 12)
        return found.view(SIMD4(0, 0, 1, 1), width: plan.room.width, height: plan.height, lines: (horizon: line, sky: line))
    }

    static func trip(_ number: Int) -> UInt64 { UInt64(number + 1) &* 0x9E37_79B9_7F4A_7C15 }

    static func rest(_ kind: Kind, _ lies: VoyageLies, in plan: VoyagePlan) -> VoyageRest {
        VoyageRest(view(kind, in: plan), from: lies.from, until: lies.until, trip: lies.trip, in: plan.room)
    }

    /// Every rest here is worked out once: a way takes a tenth of a second without the compiler's optimization.
    struct Lies: Sendable {
        var kind: Kind
        var number: Int
        var plan: VoyagePlan
        var lies: VoyageLies
        var rest: VoyageRest
        var view: VoyagePath.View
    }

    private static func row(_ kinds: [Kind], from first: Int, in plan: VoyagePlan) -> [Lies] {
        let trips = kinds.indices.map { trip(first + $0) }
        return kinds.enumerated().map { number, kind in
            let lies = VoyageLies(number, of: trips, in: plan.room)
            return Lies(kind: kind, number: number, plan: plan, lies: lies, rest: rest(kind, lies, in: plan), view: view(kind, in: plan))
        }
    }

    /// Five trips one after the other, the newest at last; the same with the newest photo of each other kind; on the other screens.
    static let five = row([.sea, .rock, .portrait, .town, .rock], from: 0, in: pro)
    static let ends = [Kind.sea, .town, .portrait, .nothing].enumerated().map { row([.nothing, $0.element], from: 10 + 2 * $0.offset, in: pro)[1] }
    static let others = row([.rock, .portrait, .sea], from: 30, in: small) + row([.town, .rock], from: 40, in: largest)
    /// The same view of the sea in six photos, twice a newest one.
    static let alike = row([.sea, .sea, .sea, .sea], from: 50, in: pro) + [row([.nothing, .sea], from: 60, in: pro)[1]]
    static var all: [Lies] { five + ends + others + alike }
    /// A long row of photos of the sea.
    static let swings = row([Kind](repeating: .sea, count: 12), from: 70, in: pro)

    /// The row as the start page has it.
    static let pages: VoyageRow = {
        var turn = 0.0
        let pages = five.map { lies -> VoyageRow.Page in
            let shade = VoyageShade(for: VoyageGlance(of: [UInt8](repeating: UInt8(90 + lies.number * 20), count: 48 * 120 * 4))!, words: pro.words)
            let photo = VoyageRow.Photo(name: "\(lies.number)", part: SIMD4(0.2, 0, 0.5, 1), spare: SIMD2(40, 40), shade: shade)
            let page = VoyageRow.Page(number: lies.number, rest: lies.rest, photo: photo, turn: turn)
            turn += lies.rest.turns
            return page
        }
        return VoyageRow(pages: pages, room: pro.room)
    }()
}
