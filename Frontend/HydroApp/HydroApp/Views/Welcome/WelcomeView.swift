import SwiftUI

/// Willkommensbildschirm: nur die Titelseite wie die Vorlage. „Einrichten“ startet die geführte Einrichtung (`SetupView`),
/// „Überspringen“ schließt sie (A8: Ausweg von Anfang an, Tun statt Lesen).
/// `onSetup` bekommt den Punkt, an dem der Finger aufsetzte (global), ohne Finger (VoiceOver, Tastatur) die Knopfmitte.
struct WelcomeView: View {
    let onSetup: (CGPoint) -> Void
    let onSkip: () -> Void

    @State private var grown = false
    @State private var buttonFrame = CGRect.zero
    @State private var touch: CGPoint?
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
            Button("Einrichten", action: start)
                .buttonStyle(PillButtonStyle(kind: .cream))
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { buttonFrame = $0 }
                // Merkt sich nur den Ort. Auslösen bleibt beim Knopf, so behält er Druckkante und Bedienungshilfen.
                .simultaneousGesture(DragGesture(minimumDistance: 0, coordinateSpace: .global).onChanged { touch = $0.startLocation })
            Button(action: onSkip) {
                // Höhe in der Beschriftung: Außen am Knopf wäre nur der Text antippbar.
                Text("Überspringen").padding(.horizontal, 16).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .font(.callout).dynamicTypeSize(...DynamicTypeSize.accessibility1).foregroundStyle(HerbsColors.cream)
        }
        .padding(.horizontal, 28).padding(.bottom, 12)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }

    /// Knopf und Geste melden sich beim Loslassen fast gleichzeitig, die Reihenfolge ist nicht fest. Deshalb erst danach den Ort lesen.
    private func start() {
        Task { onSetup(touch ?? CGPoint(x: buttonFrame.midX, y: buttonFrame.midY)) }
    }

    private var titlePage: some View {
        GeometryReader { geo in
        ScrollView {
        VStack(spacing: 28) {
            Spacer()
            GrowingHerbsLogo(size: 84)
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
