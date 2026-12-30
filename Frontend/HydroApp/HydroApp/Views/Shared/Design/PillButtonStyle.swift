import SwiftUI

/// Pille aus Liquid Glass (C78). Auf Druck antwortet das Glas selbst und die Fläche tönt sich, der Platz im Layout bleibt gleich.
/// Bei „Bewegung reduzieren“ tönt sie sich nur. Mindestens 44 pt hoch, wächst mit der Schrift.
struct PillButtonStyle: ButtonStyle {
    /// `soft`: Nebenaktion auf einer Karte (heute gleich wie `secondary`). `alert`: laufende Pumpe anhalten. `cream`: auf Markengrün.
    enum Kind { case primary, secondary, soft, alert, cream }

    var kind = Kind.primary
    /// Flach für Nebenwege („Zur Bühne“).
    var compact = false
    /// Rund, nur für ein einzelnes Symbol („Mehr“); gleiche Höhe wie die Pille daneben.
    var round = false

    func makeBody(configuration: Configuration) -> some View {
        Pill(kind: kind, compact: compact, round: round, pressed: configuration.isPressed, label: configuration.label)
    }

    private struct Pill: View {
        let kind: Kind
        let compact: Bool
        let round: Bool
        let pressed: Bool
        let label: ButtonStyleConfiguration.Label

        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @ScaledMetric(relativeTo: .body) private var height = 56.0
        @ScaledMetric(relativeTo: .body) private var compactHeight = 44.0

        /// Helle Nebenaktionen sind klares Glas, alle anderen tragen ihre Farbe.
        /// Gesperrt wird nur das Glas blasser: Mit `opacity` um den ganzen Knopf verblasste die Schrift doppelt.
        private var glass: Glass {
            let strength = isEnabled ? 1 : 0.6
            let base: Glass = switch kind {
            case .primary: .regular.tint(HydroColors.brand.opacity(strength))
            case .secondary, .soft: .regular
            case .alert: .regular.tint(HydroColors.alert.opacity(strength))
            case .cream: .regular.tint(HerbsColors.cream.opacity(strength))
            }
            return base.interactive(isEnabled && !reduceMotion)
        }
        private var ink: Color {
            switch kind {
            case .primary, .alert: HydroColors.onAccent
            case .secondary, .soft: HydroColors.ink.opacity(isEnabled ? 1 : 0.6)     // klares Glas: hier trägt die Schrift den Zustand
            case .cream: HerbsColors.creamInk
            }
        }
        private var minHeight: CGFloat { compact ? min(max(compactHeight, 44), 72) : min(max(height, 44), 84) }

        /// Nur das Glas färbt weich um. An der ganzen Pille lägen alte und neue Beschriftung kurz übereinander.
        /// Rot gilt sofort: Der Weg von Grün führte sonst durch Braun.
        private var recolor: Animation? { reduceMotion || kind == .alert ? nil : .smooth(duration: 0.3) }

        var body: some View {
            // Kapsel wie im Entwurf; bei mehrzeiligem Text (größte Schrift) begrenzt der Radius die Rundung.
            let shape = RoundedRectangle(cornerRadius: round ? minHeight / 2 : compact ? 22 : 28, style: .continuous)
            label
                .font(compact ? .subheadline.weight(.semibold) : .hydroLabel)
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)      // größer bräche „Weiter gießen“ um
                .foregroundStyle(ink)
                .padding(.horizontal, round ? 0 : 18).padding(.vertical, round ? 0 : 6)
                .frame(minWidth: round ? minHeight : nil, maxWidth: compact || round ? nil : .infinity, minHeight: minHeight)
                // Mit der Schriftfarbe getönt: Schwarz sähe man auf dem dunklen Markengrün nicht.
                .background(shape.fill(ink.opacity(pressed ? 0.12 : 0)))
                .animation(recolor) { $0.glassEffect(glass, in: shape) }
                .contentShape(shape)
                // Schnell hinein, weich zurück: Der Knopf antwortet sofort.
                .animation(reduceMotion ? nil : pressed ? .snappy(duration: 0.1) : .smooth(duration: 0.3), value: pressed)
        }
    }
}

#Preview {
    VStack(spacing: 20) {
        Button("Weiter gießen", systemImage: "play.fill") {}.buttonStyle(PillButtonStyle())
        Button("Werte ansehen", systemImage: "chevron.down") {}.buttonStyle(PillButtonStyle(kind: .secondary))
        Button("Zur Bühne", systemImage: "chevron.up") {}.buttonStyle(PillButtonStyle(kind: .secondary, compact: true))
    }
    .padding()
    .background(HerbsColors.paper)
}
