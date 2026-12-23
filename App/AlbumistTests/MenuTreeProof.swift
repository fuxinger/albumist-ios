import SwiftUI
import XCTest
@testable import Albumist

/// Z453, Mac proof only: which accessibility elements a menu with a label of its own holds, and which of them VoiceOver stops at. Not for main.
@MainActor
final class MenuTreeProof: XCTestCase {
    private struct Look: ViewModifier {
        var glass: Int
        func body(content: Content) -> some View {
            let shaped = content.font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).padding(.horizontal, 16)
                .frame(minWidth: 44, minHeight: 44).contentShape(.capsule)
            switch glass {
            case 0: shaped.glassEffect(.regular.interactive(), in: .capsule)
            case 1: shaped.glassEffect(.regular, in: .capsule)
            default: shaped.background(Color.gray.opacity(0.2), in: .capsule)
            }
        }
    }

    private struct Words: View {
        var body: some View {
            HStack(spacing: 8) {
                Text("Alle Jahre")
                Image(systemName: "chevron.down").imageScale(.small)
            }
        }
    }

    private struct YearMenu<Name: View>: View {
        @ViewBuilder var name: Name
        @State private var year: Int? = nil
        var body: some View {
            Menu {
                Picker("Jahr", selection: $year) {
                    Text("Alle Jahre").tag(Int?.none)
                    Text(verbatim: "2024").tag(Int?.some(2024))
                }
                .pickerStyle(.inline)
            } label: { name }
        }
    }

    private struct Named<Content: View>: View {
        var id: String
        @ViewBuilder var content: Content
        var body: some View {
            content.accessibilityLabel(Text("Jahr")).accessibilityValue(Text("Alle Jahre")).accessibilityIdentifier(id)
        }
    }

    private struct Page: View {
        var body: some View {
            VStack(spacing: 14) {
                Named(id: "v0.asItIs") { YearMenu { Words().modifier(Look(glass: 0)) } }
                Named(id: "v1.stillGlass") { YearMenu { Words().modifier(Look(glass: 1)) } }
                Named(id: "v2.noGlass") { YearMenu { Words().modifier(Look(glass: 2)) } }
                Named(id: "v3.combined") { YearMenu { Words().modifier(Look(glass: 0)) }.accessibilityElement(children: .combine) }
                Named(id: "v4.hiddenWords") { YearMenu { Words().accessibilityHidden(true).modifier(Look(glass: 0)) } }
                Named(id: "v5.glassOutside") { YearMenu { Words().modifier(Look(glass: 3)) }.glassEffect(.regular.interactive(), in: .capsule) }
                Named(id: "v6.systemGlass") { YearMenu { Words() }.buttonStyle(.glass) }
                YearMenu {
                    Words().modifier(Look(glass: 0)).accessibilityElement(children: .ignore).accessibilityLabel(Text("Jahr"))
                        .accessibilityValue(Text("Alle Jahre"))
                }
                .accessibilityIdentifier("v7.namedInside")
                Named(id: "v8.label") { YearMenu { Label("Alle Jahre", systemImage: "chevron.down") } }
                Button {} label: { Words().modifier(Look(glass: 0)) }.accessibilityIdentifier("v9.button")
            }
        }
    }

    func testWhatAMenuHolds() async throws {
        try FilmProofGate.require()
        XCTAssertTrue(AccessibilityHost.enabled)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Page())
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(3))
        for stop in ScreenTree.objects(in: window) {
            print("MENU_STOP \(Self.line(stop))")
        }
        var seen = Set<ObjectIdentifier>()
        func visit(_ object: NSObject, _ depth: Int, _ inside: String) {
            guard depth < 60, seen.insert(ObjectIdentifier(object)).inserted else { return }
            let id = ScreenTree.identifier(of: object), name = id.isEmpty ? inside : id
            if !name.isEmpty { print("MENU_TREE \(name) \(depth) \(Self.line(object))") }
            var below = (object.accessibilityElements ?? []).compactMap { $0 as? NSObject }
            let count = object.accessibilityElementCount()
            if below.isEmpty, count > 0, count != NSNotFound { below = (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject } }
            below += (object.automationElements ?? []).compactMap { $0 as? NSObject }
            below += (object as? UIView)?.subviews ?? []
            for child in below { visit(child, depth + 1, name) }
        }
        visit(window, 0, "")
        print("MENU_SUM \(seen.count) objects")
    }

    private static func line(_ object: NSObject) -> String {
        let frame = object.accessibilityFrame
        return "\(String(describing: type(of: object)).prefix(60)) stop=\(object.isAccessibilityElement) button=\(object.accessibilityTraits.contains(.button)) "
            + "label='\(object.accessibilityLabel ?? "")' value='\(object.accessibilityValue ?? "")' id='\(ScreenTree.identifier(of: object))' "
            + "\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))"
    }
}
