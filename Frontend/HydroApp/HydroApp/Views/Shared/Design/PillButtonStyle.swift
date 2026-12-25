import SwiftUI

/// Dicke Pille mit sichtbarer Unterkante (C54). Beim Drücken sinkt die Fläche auf die Kante; die Höhe des Knopfs bleibt gleich,
/// es verschiebt sich also nichts. Bei „Bewegung reduzieren“ tönt sie sich nur. Mindestens 44 pt hoch, wächst mit der Schrift.
struct PillButtonStyle: ButtonStyle {
    /// `soft`: Nebenaktion auf einer Karte (dort wäre die weiße Pille unsichtbar). `alert`: laufende Pumpe anhalten. `cream`: auf Markengrün.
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

        private var edge: CGFloat { compact ? 3 : 5 }
        private var sunk: CGFloat { pressed && !reduceMotion ? edge - 1 : 0 }
        private var fill: Color {
            switch kind {
            case .primary: HydroColors.brand
            case .secondary: HydroColors.card
            case .soft: HerbsColors.soft
            case .alert: HydroColors.alert
            case .cream: HerbsColors.cream
            }
        }
        private var ink: Color {
            switch kind {
            case .primary, .alert: HydroColors.onAccent
            case .secondary, .soft: HydroColors.ink
            case .cream: HerbsColors.creamInk
            }
        }
        private var minHeight: CGFloat { compact ? min(max(compactHeight, 44), 72) : min(max(height, 44), 84) }
        /// Kante: dieselbe Farbe, abgedunkelt (gefüllt) bzw. mit Schriftfarbe getönt (hell).
        private var shade: Color { kind == .primary || kind == .alert ? .black.opacity(0.36) : ink.opacity(0.26) }

        /// Nur die Fläche färbt weich um. An der ganzen Pille lägen alte und neue Beschriftung kurz übereinander.
        /// Rot gilt sofort: Der Weg von Grün führte sonst durch Braun.
        private var tint: Animation? { reduceMotion || kind == .alert ? nil : .smooth(duration: 0.3) }

        var body: some View {
            // Kapsel wie im Entwurf; bei mehrzeiligem Text (größte Schrift) begrenzt der Radius die Rundung.
            let shape = RoundedRectangle(cornerRadius: round ? minHeight / 2 : compact ? 22 : 28, style: .continuous)
            label
                .font(compact ? .subheadline.weight(.semibold) : .hydroLabel)
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)      // größer bräche „Weiter gießen“ um
                .foregroundStyle(ink)
                .padding(.horizontal, round ? 0 : 18).padding(.vertical, round ? 0 : 6)
                .frame(minWidth: round ? minHeight : nil, maxWidth: compact || round ? nil : .infinity, minHeight: minHeight)
                .background { shape.fill(fill).animation(tint, value: kind) }
                .clipShape(shape)
                .overlay { if kind == .secondary { shape.strokeBorder(HydroColors.edge) } }
                // Mit der Schriftfarbe getönt: Schwarz sähe man auf dem dunklen Markengrün nicht.
                .overlay(shape.fill(ink.opacity(pressed ? 0.1 : 0)))
                .offset(y: sunk)
                .padding(.bottom, edge)
                .background { shape.fill(fill).overlay(shape.fill(shade)).padding(.top, edge).animation(tint, value: kind) }
                .compositingGroup()      // gesperrt als Ganzes blasser, sonst scheint die Kante durch die Fläche
                .opacity(isEnabled ? 1 : 0.6)
                .contentShape(shape)
                // Schnell hinein, weich zurück: Der Knopf antwortet sofort und federt nicht nach.
                .animation(reduceMotion ? nil : pressed ? .snappy(duration: 0.1) : .spring(duration: 0.32, bounce: 0.3), value: pressed)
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
