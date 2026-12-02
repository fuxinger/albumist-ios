import XCTest
import ObjectiveC

/// What XCTest keeps of an accessibility audit finding beyond its public fields (2.12.2026): the
/// daily build's contrast run (job 143646550677) failed on Apple's "Element has no description"
/// on the start page without an element, and nothing public said which element it was, where, or
/// in which process. The finding's instance variables, and those of the objects inside it that
/// belong to XCTest or Accessibility, are read here (never written) and printed on one line, so the
/// next finding without an element says what it was (`A11Y_NOELEMENT`, AccessibilityUITests).
@MainActor
final class UITestAuditIssueDump {
    private var parts: [String] = []
    private var seen = Set<ObjectIdentifier>()

    /// The finding as one line of at most `limit` characters.
    static func describe(_ issue: XCUIAccessibilityAuditIssue, limit: Int = 1600) -> String {
        let dump = UITestAuditIssueDump()
        dump.parts.append("class \(NSStringFromClass(Swift.type(of: issue)))")
        dump.collect(issue, depth: 0, prefix: "")
        let line = dump.parts.joined(separator: "; ").replacingOccurrences(of: "\n", with: " ")
        return String(line.prefix(limit))
    }

    /// XCTest's and Accessibility's own objects are opened one level further; the element, its
    /// query and the app are not (they would read the whole tree), nor Foundation's values.
    private static func opens(_ className: String) -> Bool {
        let own = ["XC", "_XC", "AX", "_AX"].contains { className.hasPrefix($0) }
        let heavy = ["XCUIElement", "XCUIApplication", "XCUIElementQuery", "XCUIDevice"].contains { className.hasPrefix($0) }
        return own && !heavy
    }

    private func collect(_ object: AnyObject, depth: Int, prefix: String) {
        guard seen.insert(ObjectIdentifier(object)).inserted else { return }
        var current: AnyClass? = object_getClass(object)
        while let cls = current, ObjectIdentifier(cls) != ObjectIdentifier(NSObject.self) {
            var count: UInt32 = 0
            if let ivars = class_copyIvarList(cls, &count) {
                for index in 0..<Int(count) {
                    collect(ivar: ivars[index], of: object, depth: depth, prefix: prefix)
                }
                free(ivars)
            }
            current = class_getSuperclass(cls)
        }
    }

    private func collect(ivar: Ivar, of object: AnyObject, depth: Int, prefix: String) {
        let name = prefix + (ivar_getName(ivar).map { String(cString: $0) } ?? "?")
        let encoding = ivar_getTypeEncoding(ivar).map { String(cString: $0) } ?? ""
        guard encoding.hasPrefix("@") else {
            let at = UnsafeRawPointer(Unmanaged.passUnretained(object).toOpaque()).advanced(by: ivar_getOffset(ivar))
            parts.append("\(name)=\(Self.number(at: at, encoding: encoding) ?? Self.geometry(at: at, encoding: encoding) ?? "(\(encoding))")")
            return
        }
        guard let value = object_getIvar(object, ivar) else {
            parts.append("\(name)=nil")
            return
        }
        let valueObject = value as AnyObject
        let className = NSStringFromClass(Swift.type(of: valueObject))
        parts.append("\(name)=<\(className)> \(String(describing: value).prefix(240))")
        if depth < 2 && Self.opens(className) {
            collect(valueObject, depth: depth + 1, prefix: name + ".")
        }
    }

    /// A number or a truth value where the encoding says so.
    private static func number(at pointer: UnsafeRawPointer, encoding: String) -> String? {
        switch encoding {
        case "c", "C", "B": "\(pointer.loadUnaligned(as: UInt8.self))"
        case "s": "\(pointer.loadUnaligned(as: Int16.self))"
        case "S": "\(pointer.loadUnaligned(as: UInt16.self))"
        case "i", "l": "\(pointer.loadUnaligned(as: Int32.self))"
        case "I", "L": "\(pointer.loadUnaligned(as: UInt32.self))"
        case "q": "\(pointer.loadUnaligned(as: Int64.self))"
        case "Q": "\(pointer.loadUnaligned(as: UInt64.self))"
        case "f": "\(pointer.loadUnaligned(as: Float.self))"
        case "d": "\(pointer.loadUnaligned(as: Double.self))"
        default: nil
        }
    }

    /// A frame, a point or a size where the encoding says so (`CGRect.null` lies at infinity).
    private static func geometry(at pointer: UnsafeRawPointer, encoding: String) -> String? {
        func text(_ value: CGFloat) -> String { String(format: "%.0f", Double(value)) }
        if encoding.hasPrefix("{CGRect=") {
            let rect = pointer.loadUnaligned(as: CGRect.self)
            return "\(text(rect.origin.x)),\(text(rect.origin.y)) \(text(rect.size.width))x\(text(rect.size.height))"
        }
        if encoding.hasPrefix("{CGPoint=") {
            let point = pointer.loadUnaligned(as: CGPoint.self)
            return "\(text(point.x)),\(text(point.y))"
        }
        if encoding.hasPrefix("{CGSize=") {
            let size = pointer.loadUnaligned(as: CGSize.self)
            return "\(text(size.width))x\(text(size.height))"
        }
        return nil
    }
}
