import Foundation

/// The Release builds of the app read from its code (`ReleaseBuildSourceTests`): which lines a build compiles, and
/// which names its lines give that only the test build declares.
enum ShippedBuild {
    /// Declarations by name: the type that declares each (nil for a file's own) and where.
    typealias Declarations = [String: [(type: String?, at: String)]]

    /// Whether `condition` of an `#if` holds in the Release build (for the simulator or a device); nil when it names
    /// something this check does not know.
    static func holds(_ condition: String, simulator: Bool) -> Bool? {
        var parser = Condition(tokens: Condition.tokens(condition), simulator: simulator)
        guard let value = parser.or(), parser.done else { return nil }
        return value
    }

    /// Per line of `code`, whether the build compiles it; `unknown`: the lines (from 1) of conditions it cannot read.
    static func inBuild(_ code: String, simulator: Bool) -> (inBuild: [Bool], unknown: [Int]) {
        var frames: [(taken: Bool, active: Bool)] = []
        var lines: [Bool] = []
        var unknown: [Int] = []
        for (index, line) in code.components(separatedBy: "\n").enumerated() {
            let text = line.trimmingCharacters(in: .whitespaces)
            let outside = frames.allSatisfy { $0.active }
            func condition(after keyword: String) -> Bool {
                guard let value = holds(String(text.dropFirst(keyword.count)), simulator: simulator) else {
                    unknown.append(index + 1)
                    return true
                }
                return value
            }
            if text.hasPrefix("#if ") {
                let value = condition(after: "#if ")
                frames.append((value, value))
                lines.append(outside)
            } else if text.hasPrefix("#elseif "), let last = frames.indices.last {
                let value = !frames[last].taken && condition(after: "#elseif ")
                frames[last] = (frames[last].taken || value, value)
                lines.append(frames.dropLast().allSatisfy { $0.active })
            } else if text.hasPrefix("#else"), let last = frames.indices.last {
                frames[last] = (true, !frames[last].taken)
                lines.append(frames.dropLast().allSatisfy { $0.active })
            } else if text.hasPrefix("#endif") {
                if !frames.isEmpty { frames.removeLast() }
                lines.append(frames.allSatisfy { $0.active })
            } else {
                lines.append(outside)
            }
        }
        return (lines, unknown)
    }

    /// Every name of a declaration outside the build that a line in it names, as „file:line: name (declared only at
    /// …)“, and every condition the check cannot read. `files`: code without comments and strings (`AppSource.code`).
    static func problems(in files: [(path: String, code: String)], simulator: Bool) -> [String] {
        let read = files.map { ReadFile(path: $0.path, code: $0.code, simulator: simulator) }
        let unknown = read.flatMap { file in file.unknown.map { "\(file.path):\($0): condition not understood" } }
        let testOnly = testOnlyDeclarations(in: read)
        return unknown + read.flatMap { namings(of: testOnly, in: $0) }
    }

    /// The declarations only outside the build, at the start of a line or as members (4 spaces), whose names the build
    /// neither declares, labels nor binds anywhere.
    static func testOnlyDeclarations(in files: [ReadFile]) -> Declarations {
        var own: Set<String> = []
        var outside: Declarations = [:]
        for file in files {
            file.walk { index, line, tokens, type in
                let indent = line.prefix { $0 == " " }.count
                if file.inBuild[index] {
                    own.formUnion(Token.declared(tokens, labelsAndBindings: true))
                } else if indent == 0 || indent == 4 {
                    for name in Token.declared(tokens, labelsAndBindings: false) {
                        outside[name, default: []].append((indent == 4 ? type : nil, "\(file.path):\(index + 1)"))
                    }
                }
            }
        }
        return outside.filter { !own.contains($0.key) }
    }

    /// The lines of `file` in the build that name one of `testOnly`.
    static func namings(of testOnly: Declarations, in file: ReadFile) -> [String] {
        var found: [String] = []
        file.walk { index, _, tokens, type in
            guard file.inBuild[index] else { return }
            for position in tokens.indices {
                guard case .name(let name) = tokens[position], let declared = testOnly[name] else { continue }
                let types = Set(declared.map { $0.type ?? "" })
                if let shown = naming(at: position, in: tokens, ownType: type, declaredIn: types) {
                    found.append("\(file.path):\(index + 1): \(shown) (declared only at \(declared[0].at))")
                }
            }
        }
        return found
    }

    /// How the name at `position` names a declaration of `types` ("" for a file's own): bare in its own type's code or
    /// as a file's own name, as `T.name`, or as `self.name` or `Self.name` in its own type's code; nil otherwise.
    static func naming(at position: Int, in tokens: [Token], ownType: String?, declaredIn types: Set<String>) -> String? {
        guard case .name(let name) = tokens[position] else { return nil }
        let own = ownType ?? "\u{0}"
        guard position > 0, tokens[position - 1] == .mark(".") else {
            return types.contains("") || types.contains(own) ? name : nil
        }
        guard position > 1, case .name(let receiver) = tokens[position - 2] else { return nil }
        let named = types.contains(receiver) || (["self", "Self"].contains(receiver) && types.contains(own))
        return named ? "\(receiver).\(name)" : nil
    }

    /// A file read for one build: its lines, which of them the build compiles, the conditions it cannot read.
    struct ReadFile {
        let path: String
        let lines: [String]
        let inBuild: [Bool]
        let unknown: [Int]

        init(path: String, code: String, simulator: Bool) {
            self.path = path
            lines = code.components(separatedBy: "\n")
            (inBuild, unknown) = ShippedBuild.inBuild(code, simulator: simulator)
        }

        /// Each line but the `#` directives, with its tokens and the type the file opened last at the start of a line.
        func walk(_ body: (_ index: Int, _ line: String, _ tokens: [Token], _ type: String?) -> Void) {
            var type: String?
            for (index, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("#") {
                let tokens = Token.split(line)
                if line.first != " ", let opened = Token.opensType(tokens) { type = opened }
                body(index, line, tokens, type)
            }
        }
    }

}

extension ShippedBuild {
    /// A token of a line: a name (identifiers and keywords), a number or one mark.
    enum Token: Equatable {
        case name(String)
        case number
        case mark(Character)

        static let declaring: Set<String> = ["func", "var", "let", "case", "struct", "enum", "class", "actor", "typealias",
                                             "protocol"]
        static let opening: Set<String> = ["extension", "struct", "class", "enum", "actor", "protocol"]
        static let modifiers: Set<String> = ["public", "private", "fileprivate", "internal", "open", "final", "nonisolated",
                                             "indirect"]

        static func split(_ line: String) -> [Token] {
            var tokens: [Token] = []
            let characters = Array(line)
            var index = 0
            while index < characters.count {
                let character = characters[index]
                if character.isLetter || character == "_" {
                    var end = index
                    while end < characters.count, characters[end].isLetter || characters[end].isNumber || characters[end] == "_" {
                        end += 1
                    }
                    tokens.append(.name(String(characters[index..<end])))
                    index = end
                } else if character.isNumber {
                    while index < characters.count, characters[index].isNumber || characters[index] == "_" { index += 1 }
                    tokens.append(.number)
                } else {
                    if !character.isWhitespace { tokens.append(.mark(character)) }
                    index += 1
                }
            }
            return tokens
        }

        /// The names a line declares after `func`, `var`, `let`, `case` or a type's keyword, and with
        /// `labelsAndBindings` also those before „:“ and before `in`.
        static func declared(_ tokens: [Token], labelsAndBindings: Bool) -> [String] {
            var names: [String] = []
            for (index, token) in tokens.enumerated() {
                guard case .name(let name) = token else { continue }
                if index > 0, case .name(let keyword) = tokens[index - 1], declaring.contains(keyword) { names.append(name) }
                guard labelsAndBindings, index + 1 < tokens.count else { continue }
                let next = tokens[index + 1]
                if next == .mark(":") || next == .name("in") { names.append(name) }
                if next == .mark(")"), index + 2 < tokens.count, tokens[index + 2] == .name("in") { names.append(name) }
            }
            return names
        }

        /// The type a line at the start of a file opens (`extension A.B` opens `B`), after attributes and modifiers.
        static func opensType(_ tokens: [Token]) -> String? {
            var index = 0
            while index < tokens.count {
                switch tokens[index] {
                case .mark("@"):
                    index += 2
                    if index < tokens.count, tokens[index] == .mark("(") {
                        while index < tokens.count, tokens[index] != .mark(")") { index += 1 }
                        index += 1
                    }
                case .name(let word) where modifiers.contains(word):
                    index += 1
                case .name(let word) where opening.contains(word):
                    var name: String?
                    index += 1
                    while index < tokens.count, case .name(let part) = tokens[index] {
                        name = part
                        guard index + 1 < tokens.count, tokens[index + 1] == .mark(".") else { break }
                        index += 2
                    }
                    return name
                default:
                    return nil
                }
            }
            return nil
        }
    }

}

extension ShippedBuild {
    /// `#if` conditions: names, `!`, `&&`, `||` and parentheses.
    struct Condition {
        var tokens: [String]
        let simulator: Bool
        var index = 0

        var done: Bool { index == tokens.count }

        static func tokens(_ text: String) -> [String] {
            var tokens: [String] = []
            let characters = Array(text)
            var index = 0
            while index < characters.count {
                let character = characters[index]
                if character.isWhitespace {
                    index += 1
                } else if character == "&" || character == "|" {
                    tokens.append(String(characters[index..<min(index + 2, characters.count)]))
                    index += 2
                } else if character == "!" || character == "(" || character == ")" {
                    tokens.append(String(character))
                    index += 1
                } else {
                    var end = index
                    while end < characters.count, characters[end].isLetter || characters[end].isNumber || characters[end] == "_" {
                        end += 1
                    }
                    if end < characters.count, characters[end] == "(" {
                        let close = characters[end...].firstIndex(of: ")") ?? characters.count - 1
                        end = close + 1
                    }
                    tokens.append(String(characters[index..<max(end, index + 1)]))
                    index = max(end, index + 1)
                }
            }
            return tokens
        }

        mutating func or() -> Bool? {
            guard var value = and() else { return nil }
            while index < tokens.count, tokens[index] == "||" {
                index += 1
                guard let next = and() else { return nil }
                value = value || next
            }
            return value
        }

        mutating func and() -> Bool? {
            guard var value = primary() else { return nil }
            while index < tokens.count, tokens[index] == "&&" {
                index += 1
                guard let next = primary() else { return nil }
                value = value && next
            }
            return value
        }

        mutating func primary() -> Bool? {
            guard index < tokens.count else { return nil }
            let token = tokens[index]
            index += 1
            switch token {
            case "!":
                return primary().map { !$0 }
            case "(":
                let value = or()
                guard index < tokens.count, tokens[index] == ")" else { return nil }
                index += 1
                return value
            default:
                return Self.atom(token, simulator: simulator)
            }
        }

        /// One name of a condition in the Release build for the simulator or a device; nil when unknown.
        static func atom(_ token: String, simulator: Bool) -> Bool? {
            switch token {
            case "DEBUG": return false
            case "targetEnvironment(simulator)": return simulator
            case "os(iOS)", "arch(arm64)": return true
            default:
                if token.hasPrefix("canImport(") { return true }
                if token.hasPrefix("os(") || token.hasPrefix("arch(") { return false }
                return nil
            }
        }
    }
}
