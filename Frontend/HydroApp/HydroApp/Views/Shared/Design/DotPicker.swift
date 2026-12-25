import SwiftUI

/// Auswahl als kleine Punkte (C59): Der gewählte wird zur Pille mit Text, denn Punkte allein erklären sich nicht. Eigenbau, weil die
/// Seitenpunkte von Apple keinen Text zeigen. Alle Plätze zusammen sind immer gleich breit, ringsum bewegt sich nichts.
struct DotPicker<Option: Hashable>: View {
    let label: String
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String

    var body: some View {
        Dots(options: options, selection: $selection, title: title)
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)     // darüber passen drei Plätze nicht mehr nebeneinander
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
    }
}

/// Eigene Ansicht, damit die mitwachsenden Maße die Deckelung der Schrift sehen.
private struct Dots<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var pillWidth = 84.0
    @ScaledMetric(relativeTo: .subheadline) private var pillHeight = 30.0

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                Button { selection = option } label: {
                    Capsule()
                        .fill(selected ? HydroColors.brand : HydroColors.inkSecondary.opacity(0.8))
                        .frame(width: selected ? pillWidth : 10, height: selected ? pillHeight : 10)
                        .overlay {
                            Text(title(option)).font(.system(.subheadline, design: .rounded, weight: .semibold)).foregroundStyle(HydroColors.onAccent)
                                .fixedSize().opacity(selected ? 1 : 0)
                        }
                        .frame(width: selected ? pillWidth + 8 : 44, height: max(pillHeight, 44))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title(option))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: selection)
    }
}
