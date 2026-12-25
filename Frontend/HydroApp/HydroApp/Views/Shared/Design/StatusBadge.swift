import SwiftUI

/// Zustandsanzeige. Immer Symbol + Wort + Farbe, nie nur Farbe (Farbenblindheit, Sonnenlicht).
struct StatusBadge: View {
    enum Level {
        case good, notice, warning, neutral, settling

        var symbol: String {
            switch self {
            case .good: "checkmark.circle.fill"
            case .notice: "exclamationmark.circle.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .neutral: "circle.dashed"
            case .settling: "clock.arrow.circlepath"
            }
        }

        var color: Color {
            switch self {
            case .good: HydroColors.green
            case .notice: HydroColors.sunText
            case .warning: HydroColors.alert
            case .neutral, .settling: HydroColors.inkSecondary
            }
        }

        var spokenName: String {
            switch self {
            case .good: "in Ordnung"
            case .notice: "Hinweis"
            case .warning: "Warnung"
            case .neutral: "unbekannt"
            case .settling: "Läuft von selbst weiter"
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

/// Zustand als Zeile: Symbol, Wort und Farbe, bewusst ohne Rahmen, damit er nicht wie ein Knopf aussieht.
struct StatusLine: View {
    let level: StatusBadge.Level
    let text: String
    /// Eigenes Symbol samt Farbe, wo „gut“ nichts Neues sagt (Pflege: Tropfen).
    var symbol: String?
    var tint: Color?

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol ?? level.symbol)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.hydroLabel)
        .foregroundStyle(tint ?? level.color)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(level.spokenName): \(text)")
    }
}
