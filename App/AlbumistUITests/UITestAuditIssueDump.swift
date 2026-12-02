import XCTest
import ObjectiveC

/// What XCTest keeps of an accessibility audit finding beyond its public fields (2.12.2026): the
/// daily build's contrast run (job 143646550677) failed on Apple's "Element has no description"
/// on the start page without an element, and nothing public said which element it was, where, or
/// in which process. The finding's instance variables, and those of the objects inside it that
/// belong to XCTest or Accessibility, are read here (never written) and printed on one line, so the
/// next finding without an element says what it was (`A11Y_NOELEMENT`, AccessibilityUITests).
@MainActor
enum UITestAuditIssueDump {
    /// The finding as one line of at most `limit` characters.
    static func describe(_ issue: XCUIAccessibilityAuditIssue, limit: Int = 1600) -> String {
        var parts = ["class \(NSStringFromClass(Swift.type(of: issue)))"]
        var seen = Set<ObjectIdentifier>()
        collect(issue, depth: 0, prefix: "", into: &parts, seen: &seen)
        let line = parts.joined(separator: "; ").replacingOccurrences(of: "\n", with: " ")
        return String(line.prefix(limit))
    }

    /// XCTest's and Accessibility's own objects are opened one level further; the element, its
    /// query and the app are not (they would read the whole tree), nor Foundation's values.
    private static func opens(_ className: String) -> Bool {
        let own = ["XC", "_XC", "AX", "_AX"].contains { className.hasPrefix($0) }
        let heavy = ["XCUIElement", "XCUIApplication", "XCUIElementQuery", "XCUIDevice"].contains { className.hasPrefix($0) }
        return own && !heavy
    }

    private static func collect(_ object: AnyObject, depth: Int, prefix: String, into parts: inout [String],
                                seen: inout Set<ObjectIdentifier>) {
        guard seen.insert(ObjectIdentifier(object)).inserted else { return }
        var current: AnyClass? = object_getClass(object)
        while let cls = current, ObjectIdentifier(cls) != ObjectIdentifier(NSObject.self) {
            var count: UInt32 = 0
            if let ivars = class_copyIvarList(cls, &count) {
                for index in 0..<Int(count) {
                    collect(ivar: ivars[index], of: object, depth: depth, prefix: prefix, into: &parts, seen: &seen)
                }
                free(ivars)
            }
            current = class_getSuperclass(cls)
        }
    }

    private static func collect(ivar: Ivar, of object: AnyObject, depth: Int, prefix: String, into parts: inout [String],
                                seen: inout Set<ObjectIdentifier>) {
        let name = prefix + (ivar_getName(ivar).map { String(cString: $0) } ?? "?")
        let encoding = ivar_getTypeEncoding(ivar).map { String(cString: $0) } ?? ""
        guard encoding.hasPrefix("@") else {
            parts.append("\(name)=\(scalar(of: object, at: ivar, encoding: encoding))")
            return
        }
        guard let value = object_getIvar(object, ivar) else {
            parts.append("\(name)=nil")
            return
        }
        let valueObject = value as AnyObject
        let className = NSStringFromClass(Swift.type(of: valueObject))
        let text = String(String(describing: value).prefix(240))
        parts.append("\(name)=<\(className)> \(text)")
        if depth < 2 && opens(className) {
            collect(valueObject, depth: depth + 1, prefix: name + ".", into: &parts, seen: &seen)
        }
    }

    /// A number, a truth value or a frame where the encoding says so; otherwise only the encoding.
    private static func scalar(of object: AnyObject, at ivar: Ivar, encoding: String) -> String {
        let base = UnsafeRawPointer(Unmanaged.passUnretained(object).toOpaque())
        let at = base.advanced(by: ivar_getOffset(ivar))
        switch encoding {
        case "c", "C", "B": return "\(at.loadUnaligned(as: UInt8.self))"
        case "s": return "\(at.loadUnaligned(as: Int16.self))"
        case "S": return "\(at.loadUnaligned(as: UInt16.self))"
        case "i", "l": return "\(at.loadUnaligned(as: Int32.self))"
        case "I", "L": return "\(at.loadUnaligned(as: UInt32.self))"
        case "q": return "\(at.loadUnaligned(as: Int64.self))"
        case "Q": return "\(at.loadUnaligned(as: UInt64.self))"
        case "f": return "\(at.loadUnaligned(as: Float.self))"
        case "d": return "\(at.loadUnaligned(as: Double.self))"
        default: break
        }
        if encoding.hasPrefix("{CGRect=") {
            let rect = at.loadUnaligned(as: CGRect.self)
            return "\(Int(rect.minX)),\(Int(rect.minY)) \(Int(rect.width))x\(Int(rect.height))"
        }
        if encoding.hasPrefix("{CGPoint=") {
            let point = at.loadUnaligned(as: CGPoint.self)
            return "\(Int(point.x)),\(Int(point.y))"
        }
        if encoding.hasPrefix("{CGSize=") {
            let size = at.loadUnaligned(as: CGSize.self)
            return "\(Int(size.width))x\(Int(size.height))"
        }
        return "(\(encoding))"
    }
}
