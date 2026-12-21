import SwiftUI

/// Großer Knopf (mind. 44 × 44 pt, wächst mit der Schrift). Textfarbe aus `HydroColors.onAccent`.
struct BigButton: View {
    enum Style {
        case primary, water, alert, secondary

        var fill: Color {
            switch self {
            case .primary: HydroColors.green
            case .water: HydroColors.water
            case .alert: HydroColors.alert
            case .secondary: HydroColors.card
            }
        }

        var foreground: Color { self == .secondary ? HydroColors.green : HydroColors.onAccent }
    }

    let title: String
    let systemImage: String?
    let style: Style
    let action: () -> Void

    @ScaledMetric(relativeTo: .body) private var minHeight = 56.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ title: String, systemImage: String? = nil, style: Style = .primary, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.style = style
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .contentTransition(.symbolEffect(.replace))
                        .animation(reduceMotion ? nil : .default, value: systemImage)
                        .accessibilityHidden(true)
                }
                Text(title).multilineTextAlignment(.center)
            }
            .font(.hydroLabel)
            .foregroundStyle(style.foreground)
            .frame(maxWidth: .infinity, minHeight: max(minHeight, 44))
            .padding(.horizontal, 16)
            .background(style.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                if style == .secondary {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(HydroColors.green, lineWidth: 2)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
