#sourceLocation(file: "/home/user/albumist-ios/App/AlbumistTests/FilmProof/FilmProofSlate.swift", line: 1)
import SwiftUI
import UIKit

/// The film's clock in the recording (the film played `FilmProofTests.slowly`): its time in thousandths of a second, with
/// 100 s added, as 18 white or black squares at the top edge, from the highest bit; before them a white and a black one
/// to read them by, after them a check square (white when the count of white ones is odd) and a white one. Read back by
/// the thread's script, which sets the recording to the film's own pace and counts what the recording left out.
@MainActor
final class FilmClockStrip: UIView {
    static let side: CGFloat = 6
    static let left: CGFloat = 30
    /// The time's bits, and the squares with the two before and after them.
    static let bits = 18
    static let count = bits + 4
    private var squares: [CALayer] = []

    init() {
        super.init(frame: CGRect(x: Self.left, y: 0, width: Self.side * CGFloat(Self.count), height: Self.side))
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        for index in 0..<Self.count {
            let square = CALayer()
            square.frame = CGRect(x: CGFloat(index) * Self.side, y: 0, width: Self.side, height: Self.side)
            square.actions = ["backgroundColor": NSNull()]
            layer.addSublayer(square)
            squares.append(square)
        }
        show(-100)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ time: Double) {
        let value = min(max(Int(((time + 100) * 1_000).rounded()), 0), (1 << Self.bits) - 1)
        let data = (0..<Self.bits).map { (value >> (Self.bits - 1 - $0)) & 1 == 1 }
        let bits = [true, false] + data + [data.filter { $0 }.count % 2 == 1, true]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (square, white) in zip(squares, bits) { square.backgroundColor = (white ? UIColor.white : UIColor.black).cgColor }
        CATransaction.commit()
    }
}

/// Black with a small ticking counter: the cut of the recording, and the simulator keeps drawing.
struct FilmProofSlate: View {
    let label: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            Text(verbatim: "\(label)  \(String(format: "%.1f", context.date.timeIntervalSince1970.truncatingRemainder(dividingBy: 100)))")
                .font(.system(size: 15, weight: .medium).monospacedDigit())
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .ignoresSafeArea()
    }
}
