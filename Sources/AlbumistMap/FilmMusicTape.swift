import Foundation

/// The film's music as it is played: reads the recording along the cuts and the speed `FilmMusic` decides. The app keeps a fraction of a second
/// of it ready ahead of what is heard, so a cut that is told `FilmMusic.ahead` before it is due falls on its sample.
public struct FilmMusicTape: Sendable {
    /// Whole samples of the recording, left and right in turn, from `FilmTune.offset` on.
    private let samples: [Int16]
    /// Samples a second, of the recording and of what is read.
    private let pace: Double
    /// The recording as it plays (`now`), and the piece before the last cut while it fades (`before`).
    private var now: Head?
    private var before: Head?
    /// Silence until the music begins, in samples.
    private var rest = 0
    private var next: FilmMusic.Cut?
    public var rate = 1.0

    private struct Head: Sendable {
        /// In samples, with their fractions.
        var position: Double
        var age = 0
        var fade: Int
    }

    public init(samples: [Int16], pace: Double) {
        self.samples = samples
        self.pace = pace
    }

    /// The place in the recording that is read next, in its seconds; nil: nothing plays.
    public var position: Double? { now.map { FilmTune.offset + $0.position / pace } }
    public var isEmpty: Bool { samples.isEmpty }

    public mutating func order(_ cut: FilmMusic.Cut) {
        guard cut.at != nil, now != nil else {
            (rest, next, before) = (Int(max(cut.after, 0) * pace), nil, nil)
            now = Head(position: place(cut.to), fade: Int(cut.fadeIn * pace))
            return
        }
        next = cut
    }

    /// Nothing is ready any more and nothing plays (`FilmMusic.jump` into a silence): the next cut begins the music anew.
    public mutating func clear() { (now, before, next, rest) = (nil, nil, nil, 0) }

    /// The next `count` samples, written left and right.
    public mutating func read(_ count: Int, _ write: (Int, Float, Float) -> Void) {
        for index in 0..<count {
            var left = 0.0, right = 0.0
            if rest > 0 {
                rest -= 1
            } else {
                cutIfDue()
                if var head = now {
                    let gain = head.fade > 0 ? sin(min(Double(head.age) / Double(head.fade), 1) * .pi / 2) : 1
                    add(head.position, gain, &left, &right)
                    head.position += rate
                    head.age += 1
                    now = head
                }
                if var head = before {
                    add(head.position, cos(Double(head.age) / Double(max(head.fade, 1)) * .pi / 2), &left, &right)
                    head.position += rate
                    head.age += 1
                    before = head.age < head.fade ? head : nil
                }
            }
            write(index, Float(left), Float(right))
        }
    }

    private func place(_ time: Double) -> Double { (time - FilmTune.offset) * pace }

    private mutating func cutIfDue() {
        guard let cut = next, let at = cut.at, let head = now, head.position >= place(at) - 0.5 else { return }
        // Told too late, it goes on where it would be by now.
        now = Head(position: place(cut.to) + max(head.position - place(at), 0), fade: Int(cut.fadeIn * pace))
        before = cut.fadeOut > 0 ? Head(position: head.position, fade: Int(cut.fadeOut * pace)) : nil
        next = nil
    }

    /// Between two samples as a smooth curve through four of them has it; on a whole one the sample itself.
    private func add(_ position: Double, _ gain: Double, _ left: inout Double, _ right: inout Double) {
        let whole = Int(position.rounded(.down)), share = position - Double(whole)
        guard whole >= 1, (whole + 2) * 2 + 1 < samples.count else { return }
        left += value(whole * 2, share) * gain
        right += value(whole * 2 + 1, share) * gain
    }

    private func value(_ index: Int, _ share: Double) -> Double {
        let b = Double(samples[index]) / 32_768
        guard share > 0 else { return b }
        let a = Double(samples[index - 2]) / 32_768, c = Double(samples[index + 2]) / 32_768, d = Double(samples[index + 4]) / 32_768
        return b + 0.5 * share * (c - a + share * (2 * a - 5 * b + 4 * c - d + share * (3 * (b - c) + d - a)))
    }
}
