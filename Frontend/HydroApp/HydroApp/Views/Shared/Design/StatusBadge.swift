import SwiftUI

/// Zustandsanzeige. Immer Symbol + Wort + Farbe, nie nur Farbe (Farbenblindheit, Sonnenlicht).
struct StatusBadge: View {
    enum Level {
        case good, notice, warning, neutral

        var symbol: String {
            switch self {
            case .good: "checkmark.circle.fill"
            case .notice: "exclamationmark.circle.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .neutral: "circle.dashed"
            }
        }

        var color: Color {
            switch self {
            case .good: HydroColors.green
            case .notice: HydroColors.sunText
            case .warning: HydroColors.alert
            case .neutral: HydroColors.inkSecondary
            }
        }

        var spokenName: String {
            switch self {
            case .good: "in Ordnung"
            case .notice: "Hinweis"
            case .warning: "Warnung"
            case .neutral: "unbekannt"
            }
        }
    }

    let level: Level
    let text: String

    init(_ level: Level, _ text: String) {
        self.level = level
        self.text = text
    }

    var body: some View {
        Label {
            // Bei größter Schrift gedeckelt und nur zwischen Wörtern umbrochen (kein „Was-/ser“).
            Text(text).font(.hydroLabel).foregroundStyle(HydroColors.ink).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: level.symbol).foregroundStyle(level.color)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        // Kein Capsule: bei größter Schrift bricht der Text auf mehrere Zeilen um und würde am Rand kleben.
        .background(HydroColors.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(level.color, lineWidth: 1.5))
        .softChange(text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(level.spokenName): \(text)")
    }
}
