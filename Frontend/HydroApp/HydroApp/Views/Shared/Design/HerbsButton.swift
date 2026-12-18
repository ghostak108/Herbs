import SwiftUI

/// Pillen-Button der Marke: Creme-Fläche, Großbuchstaben, optionaler Pfeil. Mind. 44 pt hoch, wächst mit der Schrift.
struct HerbsButton: View {
    let title: String
    var systemImage: String? = "arrow.right"
    let action: () -> Void

    @ScaledMetric(relativeTo: .body) private var minHeight = 60.0
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: {
            HStack(spacing: 12) {
                Text(title.uppercased()).kerning(1.5).lineLimit(1).minimumScaleFactor(0.5)
                if let systemImage { Image(systemName: systemImage).accessibilityHidden(true) }
            }
            .font(.herbsButton)
            .foregroundStyle(HerbsColors.creamInk)
            .frame(maxWidth: .infinity, minHeight: max(minHeight, 44))
            .padding(.horizontal, 24).padding(.vertical, 8)
            // Capsule = immer volle Pille; Text schrumpft statt mitten im Wort umzubrechen.
            .background(HerbsColors.cream, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(HerbsPressStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityLabel(title)
    }
}

/// Leichtes Einsinken beim Drücken; bei „Bewegung reduzieren“ nur Abdunkeln.
private struct HerbsPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(reduceMotion ? nil : .smooth(duration: 0.15), value: configuration.isPressed)
    }
}
