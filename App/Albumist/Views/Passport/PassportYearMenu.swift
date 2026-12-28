import SwiftUI

/// The year of the overview, the map and the list of countries: „Mein Reisejahr“. Its look lies on its label, as in `EarthTools.year`.
struct PassportYearMenu: View {
    var years: [Int]
    /// Nil: all years.
    @Binding var year: Int?
    /// The map's nearer view as the user chose it: a new year opens on its own again.
    @Binding var europe: Bool?
    /// Next to „Welt, Europa“ it is as high as that; the finger has 44 points of height there too.
    var isBeside = false

    var body: some View {
        Menu {
            Picker("Jahr", selection: Binding(get: { year }, set: { (year, europe) = ($0, nil) })) {
                Text("Alle Jahre").tag(Int?.none)
                ForEach(years, id: \.self) { Text(verbatim: String($0)).tag(Int?.some($0)) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 8) {
                year.map { Text(verbatim: String($0)) } ?? Text("Alle Jahre")
                Image(systemName: "chevron.down").imageScale(.small)
            }
            .font(isBeside ? .subheadline : .body)
            .fontWeight(.medium)
            .foregroundStyle(PassportStyle.petrol)
            .padding(.horizontal, isBeside ? 16 : 20)
            .frame(minHeight: isBeside ? 32 : Theme.buttonHeight)
            .glassEffect(.regular.interactive(), in: .capsule)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("Jahr"))
        .accessibilityValue(year.map { Text(verbatim: String($0)) } ?? Text("Alle Jahre"))
        .accessibilityIdentifier("passport.year")
    }
}
