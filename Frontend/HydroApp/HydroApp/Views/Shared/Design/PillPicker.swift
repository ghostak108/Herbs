import SwiftUI

/// Umschalter im Pillen-Look (C55): Die helle Fläche gleitet zur Auswahl, die Texte stehen still. Anders als der Umschalter des Systems
/// wächst er mit der Schrift. Mindestens 44 pt hoch; bei „Bewegung reduzieren“ springt die Fläche.
struct PillPicker<Option: Hashable>: View {
    let label: String
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var height = 44.0

    private let thumb = RoundedRectangle(cornerRadius: 24, style: .continuous)

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                Button { selection = option } label: {
                    Text(title(option)).font(.hydroLabel).foregroundStyle(selected ? HydroColors.ink : HydroColors.inkSecondary).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: min(max(height, 44), 72))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .background(alignment: .leading) {
            // Eine einzige Fläche, die gleitet: Zwei überblendete wären unterwegs durchscheinend.
            GeometryReader { geo in
                let width = geo.size.width / CGFloat(max(options.count, 1))
                thumb.fill(scheme == .dark ? HerbsColors.soft : HydroColors.card).shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                    .frame(width: width)
                    .offset(x: width * CGFloat(options.firstIndex(of: selection) ?? 0))
                    .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: selection)
            }
        }
        .padding(4)
        .background(scheme == .dark ? HydroColors.card : HydroColors.ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
