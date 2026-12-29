#if ALBUMIST_OWNER
import SwiftUI
import WidgetKit

/// Four bars that one tap moves in four ways, so that one build also says which way iOS carries out when the shade jumps, and under them the
/// numbers of the test: the widgets share no folder with the app, so its diagnostic report cannot show them.
struct BarsTestView: View {
    let entry: TapEntry

    private static let block = 44.0
    private static let label = 104.0
    private static let margin = 14.0

    var body: some View {
        WidgetTapStore.change { $0.drew(.bars, at: .now) }
        return VStack(spacing: 5) {
            row("1 Schieben") { block.offset(x: isOpen ? way : 0).animation(.easeInOut(duration: 1.6), value: isOpen) }
            // As in Apple's example: another view for every state, and the old one is pushed out.
            row("2 Wechseln") {
                block.frame(maxWidth: .infinity, alignment: isOpen ? .trailing : .leading).id(isOpen).transition(.push(from: isOpen ? .leading : .trailing))
            }
            row("3 Überblenden") {
                ZStack(alignment: .leading) {
                    block.opacity(isOpen ? 0 : 1)
                    block.offset(x: way).opacity(isOpen ? 1 : 0)
                }
                .animation(.easeInOut(duration: 1.6), value: isOpen)
            }
            row("4 Von allein") { block.offset(x: isOpen ? way : 0) }
            numbers
        }
        .padding(.horizontal, Self.margin)
        .padding(.vertical, 10)
        .frame(width: entry.size.width, height: entry.size.height)
        .background(Color(red: 0.95, green: 0.94, blue: 0.91))
    }

    private var isOpen: Bool { entry.isOpen }
    /// How far a bar moves.
    private var way: Double { entry.size.width - 2 * Self.margin - Self.label - Self.block }
    private static let ink = Color(red: 0.2, green: 0.2, blue: 0.22)
    private var block: some View {
        RoundedRectangle(cornerRadius: 5).fill(Color(red: 0.13, green: 0.36, blue: 0.68)).frame(width: Self.block)
    }

    private func row(_ name: String, @ViewBuilder bar: () -> some View) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: name).font(.system(size: 12, weight: .medium)).foregroundStyle(Self.ink).frame(width: Self.label, alignment: .leading)
            bar()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Self.ink.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
                .clipped()
        }
        .frame(maxHeight: .infinity)
    }

    private var numbers: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(entry.lines.enumerated()), id: \.offset) { index, line in
                let isWarning = entry.isWarned && index == entry.lines.count - 1
                Text(verbatim: line).foregroundStyle(isWarning ? .red : Self.ink).fontWeight(isWarning ? .bold : .regular)
            }
        }
        .font(.system(size: 10).monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
