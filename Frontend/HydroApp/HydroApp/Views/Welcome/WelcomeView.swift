import SwiftUI

/// Willkommensbildschirm: nur die Titelseite wie die Vorlage. „Einrichten“ startet die geführte Einrichtung (`SetupView`),
/// „Überspringen“ schließt sie (A8: Ausweg von Anfang an, Tun statt Lesen).
/// `onSetup` bekommt den Punkt, an dem der Finger aufsetzte (global), ohne Finger (VoiceOver, Tastatur) die Knopfmitte.
struct WelcomeView: View {
    let onSetup: (CGPoint) -> Void
    let onSkip: () -> Void

    @State private var grown = false
    @State private var touch = CGPoint.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            HerbsBackground()
            titlePage
        }
        // Die Button-Leiste liegt außerhalb des Seiteninhalts, damit sie bei jeder Schriftgröße an derselben Stelle bleibt.
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .onAppear {
            guard !reduceMotion else { grown = true; return }
            withAnimation(.easeOut(duration: 1.1)) { grown = true }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 16) {
            Button("Einrichten") { Task { onSetup(touch) } }
                .buttonStyle(PillButtonStyle(kind: .cream))
                .tracksTouch($touch)
            Button(action: onSkip) {
                // Höhe in der Beschriftung: Außen am Knopf wäre nur der Text antippbar.
                Text("Überspringen").padding(.horizontal, 16).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .font(.callout).dynamicTypeSize(...DynamicTypeSize.accessibility2).foregroundStyle(HerbsColors.cream)
        }
        .padding(.horizontal, 28).padding(.bottom, 12)
        .frame(maxWidth: 456)
        .frame(maxWidth: .infinity)
    }

    private var titlePage: some View {
        GeometryReader { geo in
        ScrollView {
        VStack(spacing: 28) {
            Spacer()
            GrowingHerbsLogo(size: geo.size.width > 600 ? 132 : 96)
            HerbsWordmark(tagline: WelcomeRules.tagline, uppercaseTagline: false)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(grown ? 1 : 0).offset(y: grown ? 0 : 10)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.9).delay(0.4), value: grown)
            Spacer()
            if let terms = WelcomeRules.termsLine {
                Text(terms).font(.caption2).foregroundStyle(HerbsColors.cream).multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 28).padding(.top, 48)
        .frame(maxWidth: .infinity, minHeight: geo.size.height)
        }
        .scrollBounceBehavior(.basedOnSize)
        }
    }
}

#Preview("Willkommen") { WelcomeView(onSetup: { _ in }, onSkip: {}) }
