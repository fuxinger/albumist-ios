import Foundation
@testable import AlbumistOwnWorld

/// An invented landscape and photos taken in it, for the rules that find a photo's direction (A272). No real place, no real photo.
/// The photos are drawn from the land's formula itself, not from the maps and skylines that the rules use.
struct InventedLand: Sendable {
    struct Peak: Sendable { let east, north, height, width: Double }

    let peaks: [Peak]
    /// What lies below this is under the sea.
    var base = 300.0

    /// Mountains all around, no two alike.
    static let mountains = InventedLand(peaks: [
        Peak(east: 5_200, north: 2_400, height: 2_300, width: 1_500), Peak(east: 6_900, north: -1_300, height: 1_500, width: 900),
        Peak(east: 3_400, north: 6_800, height: 1_900, width: 1_900), Peak(east: -2_300, north: 7_900, height: 2_600, width: 1_200),
        Peak(east: -7_400, north: 4_100, height: 1_700, width: 1_600), Peak(east: -5_600, north: -2_900, height: 2_100, width: 1_100),
        Peak(east: -1_200, north: -6_700, height: 1_400, width: 1_300), Peak(east: 4_600, north: -7_300, height: 2_500, width: 1_700),
        Peak(east: 11_800, north: 6_100, height: 3_100, width: 2_100), Peak(east: -12_700, north: -8_800, height: 2_900, width: 2_400)
    ])
    /// An island's bay: land in the west and north, open sea in the south and east.
    static let bay = InventedLand(peaks: [
        Peak(east: -1_900, north: 1_500, height: 720, width: 700), Peak(east: -3_100, north: -400, height: 560, width: 620),
        Peak(east: -600, north: 3_300, height: 640, width: 800), Peak(east: 1_700, north: 2_900, height: 430, width: 480),
        Peak(east: -2_600, north: -2_300, height: 380, width: 520), Peak(east: 2_700, north: 1_300, height: 210, width: 260)
    ], base: -60)

    func height(_ place: SIMD2<Double>) -> Double {
        max(0, peaks.reduce(base) { sum, peak in
            let away = place - SIMD2(peak.east, peak.north), near = 1 + (away.x * away.x + away.y * away.y) / (peak.width * peak.width)
            return sum + peak.height / (near * near)
        })
    }

    func layer(_ count: Int, _ step: Double, water: Bool = false) -> LandingGround.Layer {
        let middle = Double(count - 1) / 2
        var heights: [Float] = []
        heights.reserveCapacity(count * count)
        for row in 0..<count {
            for column in 0..<count { heights.append(Float(height(SIMD2((Double(column) - middle) * step, (middle - Double(row)) * step)))) }
        }
        return LandingGround.Layer(count: count, step: step, east: 0, north: 0, heights: heights, water: water ? heights.map { $0 <= 0 ? 1 : 0 } : [])
    }

    var ground: LandingGround {
        LandingGround(near: layer(501, 40), middle: layer(561, 120), wide: layer(301, 360), shore: layer(401, 20, water: true))
    }

    // MARK: A photo

    /// How high the land stands against the sky in one direction, in degrees.
    private func top(_ direction: Double, from place: SIMD2<Double>, eye: Double) -> Double {
        let way = SIMD2(sin(direction * .pi / 180), cos(direction * .pi / 180))
        var best = -Double.infinity, distance = 40.0
        while distance < 50_000 {
            best = max(best, (height(place + way * distance) - eye) / distance - distance * 0.87 / 12_742_000)
            distance += max(20, distance * 0.012)
        }
        return atan(best) * 180 / .pi
    }

    /// What the network would see: sky, mountain and water. `hidden`: a cloud lies over everything above so many degrees, and it counts as sky.
    func picture(at place: SIMD2<Double>, eye: Double, direction: Double, camera: LandingCamera, size: (Int, Int) = (640, 480)) -> LandingPicture {
        let (width, height) = size, long = Double(max(width, height)), cell = 4
        var tops: [Int: Double] = [:]
        var sky = [UInt8](repeating: 0, count: width * height)
        var kinds = [UInt8](repeating: 0, count: width / cell * (height / cell) * 8)
        for row in 0..<height {
            for column in 0..<width {
                let look = camera.look(x: (Double(column) + 0.5 - Double(width) / 2) / long, y: (Double(row) + 0.5 - Double(height) / 2) / long)
                let number = Int(((direction + look.aside) / 0.05).rounded())
                let top = tops[number] ?? self.top(Double(number) * 0.05, from: place, eye: eye)
                tops[number] = top
                if look.up > top { sky[row * width + column] = 1 }
                guard row % cell == cell / 2, column % cell == cell / 2 else { continue }
                var kind = LandingPicture.Kind.mountain
                if look.up > top { kind = .sky } else if look.up < -0.05 {
                    let away = eye / tan(-look.up * .pi / 180), angle = (direction + look.aside) * .pi / 180
                    if self.height(place + SIMD2(sin(angle), cos(angle)) * away) <= 0 { kind = .water }
                }
                kinds[(kind.rawValue * (height / cell) + row / cell) * (width / cell) + column / cell] = 255
            }
        }
        return LandingPicture(width: width, height: height, sky: sky, kinds: kinds, kindsWidth: width / cell)!
    }
}
