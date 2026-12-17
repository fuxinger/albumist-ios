import SwiftUI
import UIKit

/// A year on Apple's wheel, turned right where it stands: "Seit September 2023" on the home question's card (Fuchs
/// 17.12.2026: „man kann die Jahre direkt dort scrollen“). UIKit's picker rather than SwiftUI's wheel: this one is exactly
/// as wide as a year (SwiftUI's keeps the touches of a 320 pt wide wheel), and its years grow with the text size like the
/// words beside it. While disabled it takes no touch, and a turn by VoiceOver goes back to the year shown.
struct YearWheel: UIViewRepresentable {
    @Binding var year: Int
    var years: ClosedRange<Int>
    /// One year's row (`@ScaledMetric` of the card); the wheel shows three: the year, one before, one after.
    var rowHeight: CGFloat
    /// VoiceOver's name of the wheel before its year: "Seit September".
    var label: String
    /// For the UI tests ("homeQuestion.since").
    var identifier: String

    func makeCoordinator() -> Coordinator { Coordinator(wheel: self) }

    func makeUIView(context: Context) -> UIPickerView {
        let picker = UIPickerView()
        picker.dataSource = context.coordinator
        picker.delegate = context.coordinator
        picker.accessibilityIdentifier = identifier
        return picker
    }

    func updateUIView(_ picker: UIPickerView, context: Context) {
        let coordinator = context.coordinator
        let enabled = context.environment.isEnabled
        let changed = coordinator.wheel.years != years || coordinator.wheel.rowHeight != rowHeight
            || coordinator.wheel.label != label || coordinator.enabled != enabled
        coordinator.wheel = self
        coordinator.enabled = enabled
        picker.isUserInteractionEnabled = enabled
        if changed { picker.reloadAllComponents() }
        if years.contains(year), picker.selectedRow(inComponent: 0) != year - years.lowerBound {
            picker.selectRow(year - years.lowerBound, inComponent: 0, animated: false)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIPickerView, context: Context) -> CGSize? {
        let digits = ("0000" as NSString).size(withAttributes: [.font: Self.font(uiView.traitCollection)]).width
        return CGSize(width: ceil(digits) + 2 * Theme.Spacing.l, height: rowHeight * 3)
    }

    static func font(_ traits: UITraitCollection) -> UIFont {
        UIFont.preferredFont(forTextStyle: .title3, compatibleWith: traits)
    }

    @MainActor
    final class Coordinator: NSObject, UIPickerViewDataSource, UIPickerViewAccessibilityDelegate {
        var wheel: YearWheel
        var enabled = true

        init(wheel: YearWheel) {
            self.wheel = wheel
        }

        func numberOfComponents(in pickerView: UIPickerView) -> Int { 1 }

        func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int { wheel.years.count }

        func pickerView(_ pickerView: UIPickerView, rowHeightForComponent component: Int) -> CGFloat { wheel.rowHeight }

        func pickerView(_ pickerView: UIPickerView, viewForRow row: Int, forComponent component: Int, reusing view: UIView?) -> UIView {
            let label = view as? UILabel ?? UILabel()
            label.font = YearWheel.font(pickerView.traitCollection)
            label.textAlignment = .center
            label.textColor = enabled ? .label : .secondaryLabel
            label.text = (wheel.years.lowerBound + row).formatted(.number.grouping(.never))
            return label
        }

        func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
            // Not while the card waits: VoiceOver can still turn a wheel that takes no touch. Back to the year shown.
            guard enabled else {
                if wheel.years.contains(wheel.year) {
                    pickerView.selectRow(wheel.year - wheel.years.lowerBound, inComponent: 0, animated: false)
                }
                return
            }
            wheel.year = wheel.years.lowerBound + row
        }

        func pickerView(_ pickerView: UIPickerView, accessibilityLabelForComponent component: Int) -> String? { wheel.label }
    }
}
