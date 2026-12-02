import Foundation
import Testing
import AlbumistTestSupport

/// Fuchs' iPhone test (2.12.2026, I-05): "das X muss einige Male geklickt werden, bis es schließt". The map's X was a
/// plain button with its circle put on outside its label: a plain button takes taps only where its label draws, here
/// the xmark of about 17 points, not the 44-point circle around it. The UI tests had tapped each button in its middle,
/// on the symbol, and never saw it (test gap, closed by `WorldMapUITests.tapOffTheSymbol`).
@Suite("Buttons take taps on the whole shape they show")
struct ButtonHitAreaSourceTests {
    @Test("Every plain button with its shape outside its label gives the label that shape to take taps")
    func plainButtonsTakeTapsOnTheirShape() throws {
        var found: [String] = []
        for file in AppSource.swiftFiles(under: "App/Albumist") {
            let source = try AppSource.read(file)
            found += ButtonHitArea.uncovered(in: source).map { "\(file):\($0)" }
        }
        #expect(found.isEmpty, "A tap on the shape beside the symbol does nothing: \(found)")
    }

    @Test("The check finds the map's X as it was and passes it as it is now")
    func checkFindsTheMapsX() {
        let before = """
        Button(action: onClose) {
            Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: buttonSide, height: buttonSide)
        }
        .buttonStyle(.plain)
        .background(.regularMaterial, in: Circle())
        .accessibilityLabel(Text("Schließen"))
        """
        #expect(ButtonHitArea.uncovered(in: before) == [4])
        let after = before.replacingOccurrences(of: "height: buttonSide)\n", with: "height: buttonSide)\n        .contentShape(Circle())\n")
        #expect(ButtonHitArea.uncovered(in: after).isEmpty)
    }

    @Test("A shape inside the label, another style, a title button and a container: told apart")
    func otherCases() {
        // The shape inside the label is part of what takes taps.
        let inside = """
        Button { selection = .home } label: {
            Image(systemName: "xmark").frame(width: 44, height: 44)
                .background(Color.gray, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Schließen"))
        """
        #expect(ButtonHitArea.uncovered(in: inside).isEmpty)
        // A label closure after "label:", on one line with the style and the shape.
        let labelClosure = """
        Button { play() } label: { Label("Abspielen", systemImage: "play.fill").padding(12) }.buttonStyle(.plain).background(.thinMaterial, in: Capsule())
        """
        #expect(ButtonHitArea.uncovered(in: labelClosure) == [1])
        // A title button cannot give its text a shape: it is found too.
        let title = """
        Button("Fertig") { done() }
            .buttonStyle(.plain)
            .padding(8)
            .glassEffect()
        """
        #expect(ButtonHitArea.uncovered(in: title) == [2])
        // A system style draws its own shape and takes taps on all of it.
        let bordered = """
        Button(action: close) { Image(systemName: "xmark") }
            .buttonStyle(.bordered)
            .background(.regularMaterial, in: Circle())
        """
        #expect(ButtonHitArea.uncovered(in: bordered).isEmpty)
        // The style set on a container for the buttons in it: not one button's shape.
        let container = """
        HStack { Button("A") { a() } }
            .buttonStyle(.plain)
            .background(.bar)
        """
        #expect(ButtonHitArea.uncovered(in: container).isEmpty)
        // A shape in a comment or a later, separate view is no part of the button.
        let separate = """
        Button(action: close) { Image(systemName: "xmark") }
            .buttonStyle(.plain)
            // .background(.regularMaterial, in: Circle())
            .accessibilityLabel(Text("Schließen"))
        Text("x").background(.red)
        """
        #expect(ButtonHitArea.uncovered(in: separate).isEmpty)
    }
}

/// Finds plain buttons whose visible shape (a background or glass put on after the style) is larger than what takes
/// their taps (their label), unless the label has a `.contentShape(`. Comments and strings do not count.
enum ButtonHitArea {
    static let styles = [".buttonStyle(.plain)", ".buttonStyle(.borderless)", ".buttonStyle(PlainButtonStyle())"]
    /// Modifiers that draw a shape around the button.
    static let shapes: Set<String> = ["background", "glassEffect"]

    /// The lines (from 1) of the styles of such buttons in `source`.
    static func uncovered(in source: String) -> [Int] {
        let code = Array(AppSource.code(source).unicodeScalars)
        var lines: [Int] = []
        for style in styles {
            let wanted = Array(style.unicodeScalars)
            var index = 0
            while let at = find(wanted, in: code, from: index) {
                index = at + wanted.count
                guard !Set(modifiers(after: index, in: code)).isDisjoint(with: shapes) else { continue }
                switch label(before: at, in: code) {
                case .notAButton: continue
                case .label(let range):
                    if !String(String.UnicodeScalarView(code[range])).contains(".contentShape(") { lines.append(line(of: at, in: code)) }
                case .title: lines.append(line(of: at, in: code))
                }
            }
        }
        return lines.sorted()
    }

    static func find(_ wanted: [Unicode.Scalar], in code: [Unicode.Scalar], from start: Int) -> Int? {
        guard wanted.count <= code.count, start <= code.count - wanted.count else { return nil }
        for i in start...(code.count - wanted.count) where code[i] == wanted[0] && Array(code[i..<(i + wanted.count)]) == wanted {
            return i
        }
        return nil
    }

    /// The names of the modifiers chained on after `start` (`.name(…)` at the chain's own level, on the same line or
    /// on the lines that go on with "."), until the chain ends.
    static func modifiers(after start: Int, in code: [Unicode.Scalar]) -> [String] {
        var names: [String] = []
        var depth = 0
        var i = start
        while i < code.count {
            let c = code[i]
            if "([{".unicodeScalars.contains(c) {
                depth += 1
            } else if ")]}".unicodeScalars.contains(c) {
                depth -= 1
                if depth < 0 { break }
            } else if depth == 0 {
                guard let next = chainGoesOn(at: i, in: code, names: &names) else { break }
                i = next
                continue
            }
            i += 1
        }
        return names
    }

    /// At `i`, outside any brackets: where the chain goes on after a modifier's name or a line break that leads to the
    /// next ".", or nil where it ends.
    static func chainGoesOn(at i: Int, in code: [Unicode.Scalar], names: inout [String]) -> Int? {
        let c = code[i]
        if c == "." {
            var j = i + 1
            var name = String.UnicodeScalarView()
            while j < code.count, CharacterSet.alphanumerics.contains(code[j]) || code[j] == "_" {
                name.append(code[j])
                j += 1
            }
            names.append(String(name))
            return j
        }
        if c == "\n" {
            var j = i + 1
            while j < code.count, CharacterSet.whitespacesAndNewlines.contains(code[j]) { j += 1 }
            return j < code.count && code[j] == "." ? j : nil
        }
        return CharacterSet.whitespaces.contains(c) ? i + 1 : nil
    }

    enum Label {
        case label(Range<Int>)
        /// `Button("…") { action }`: its label is the title.
        case title
        case notAButton
    }

    /// What the style at `styleAt` is put on: the label closure of a `Button` (`Button(action:) { … }` or
    /// `… label: { … }`), a button with a title, or something else.
    static func label(before styleAt: Int, in code: [Unicode.Scalar]) -> Label {
        var i = styleAt - 1
        while i >= 0, CharacterSet.whitespacesAndNewlines.contains(code[i]) { i -= 1 }
        guard i >= 0, code[i] == "}", let open = matching(open: "{", close: "}", before: i, in: code) else { return .notAButton }
        var k = open - 1
        while k >= 0, CharacterSet.whitespacesAndNewlines.contains(code[k]) { k -= 1 }
        let before = String(String.UnicodeScalarView(code[max(0, k - 5)...max(0, k)]))
        if before.hasSuffix("label:") { return .label((open + 1)..<i) }
        guard k >= 0, code[k] == ")", let paren = matching(open: "(", close: ")", before: k, in: code) else { return .notAButton }
        let start = max(0, paren - 6)
        guard String(String.UnicodeScalarView(code[start..<paren])).hasSuffix("Button") else { return .notAButton }
        let arguments = String(String.UnicodeScalarView(code[paren..<k]))
        return arguments.contains("action:") ? .label((open + 1)..<i) : .title
    }

    /// The `open` that matches the `close` at `index`.
    static func matching(open: Unicode.Scalar, close: Unicode.Scalar, before index: Int, in code: [Unicode.Scalar]) -> Int? {
        var depth = 0
        var i = index
        while i >= 0 {
            if code[i] == close { depth += 1 } else if code[i] == open {
                depth -= 1
                if depth == 0 { return i }
            }
            i -= 1
        }
        return nil
    }

    static func line(of index: Int, in code: [Unicode.Scalar]) -> Int {
        code[..<index].reduce(1) { $0 + ($1 == "\n" ? 1 : 0) }
    }
}
