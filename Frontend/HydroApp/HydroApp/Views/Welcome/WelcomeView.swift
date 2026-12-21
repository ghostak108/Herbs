import SwiftUI

/// Willkommensbildschirm: nur die Titelseite wie die Vorlage. „Einrichten“ startet die geführte Einrichtung (`SetupView`),
/// „Überspringen“ schließt sie (A8: Ausweg von Anfang an, Tun statt Lesen).
/// `onFinish(true)` = „Einrichten“, `onFinish(false)` = „Überspringen“.
struct WelcomeView: View {
    let onFinish: (_ startSetup: Bool) -> Void

    @State private var grown = false
    @State private var breathing = false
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
            withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true).delay(1.2)) { breathing = true }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 16) {
            HerbsButton(title: "Einrichten") { onFinish(true) }
                .scaleEffect(breathing && !reduceMotion ? 1.025 : 1)
            Button("Überspringen") { onFinish(false) }
                .font(.callout).dynamicTypeSize(...DynamicTypeSize.accessibility1).foregroundStyle(HerbsColors.cream).frame(minHeight: 44)
        }
        .padding(.horizontal, 28).padding(.bottom, 12)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }

    private var titlePage: some View {
        GeometryReader { geo in
        ScrollView {
        VStack(spacing: 28) {
            Spacer()
            HerbsLogo(size: 84)
                .scaleEffect(grown ? 1 : 0.6, anchor: .bottom).opacity(grown ? 1 : 0)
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

#Preview("Willkommen") { WelcomeView { _ in } }
