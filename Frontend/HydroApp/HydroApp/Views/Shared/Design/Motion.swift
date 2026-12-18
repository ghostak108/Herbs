import SwiftUI

/// Kleine, wiederverwendbare Animationsbausteine. Alle respektieren „Bewegung reduzieren“
/// (`accessibilityReduceMotion`): dann ohne Bewegung, Zustand bleibt über Symbol + Wort + Farbe lesbar.

private struct RollingNumber<V: Equatable>: ViewModifier {
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: value)
    }
}

/// Karte blendet gestaffelt ein (je Index ein kurzer Versatz). Läuft nur beim ersten Erscheinen.
private struct StaggeredAppear: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .onAppear {
                guard !shown else { return }
                if reduceMotion { shown = true; return }
                withAnimation(.smooth(duration: 0.45).delay(min(Double(index), 6) * 0.07)) { shown = true }
            }
    }
}

/// Weiche Überblendung bei Zustandswechsel (z. B. Abzeichen „Alles in Ordnung“ → „Bald nachsehen“).
private struct SoftChange<V: Equatable>: ViewModifier {
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(.opacity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: value)
    }
}

/// Kurve „zeichnet sich ein“: von links nach rechts aufgedeckt, nur beim ersten Erscheinen.
private struct DrawIn: ViewModifier {
    @State private var progress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .mask {
                GeometryReader { geo in
                    Rectangle().frame(width: geo.size.width * (reduceMotion ? 1 : progress))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeOut(duration: 0.9)) { progress = 1 }
            }
    }
}

/// Neuer Bereich blendet beim Erscheinen sanft ein (Tab-/Sidebar-Wechsel).
private struct FadeInOnAppear: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeOut(duration: 0.25)) { shown = true }
            }
            .onDisappear { shown = false }
    }
}

extension View {
    /// Sanftes Einblenden beim Erscheinen (z. B. Seitenwechsel).
    func fadeInOnAppear() -> some View { modifier(FadeInOnAppear()) }
    /// Verlaufskurve wird beim Erscheinen von links nach rechts aufgedeckt.
    func drawIn() -> some View { modifier(DrawIn()) }
    /// Zahlen rollen beim Wertwechsel.
    func rollingNumber<V: Equatable>(_ value: V) -> some View { modifier(RollingNumber(value: value)) }
    /// Gestaffeltes Erscheinen; `index` = Reihenfolge der Karte.
    func staggeredAppear(index: Int) -> some View { modifier(StaggeredAppear(index: index)) }
    /// Weiche Überblendung, wenn sich `value` ändert.
    func softChange<V: Equatable>(_ value: V) -> some View { modifier(SoftChange(value: value)) }
    /// Haptik (iPhone/Trackpad) bei Änderung von `trigger`, z. B. Schalter.
    func hapticOnChange<T: Equatable>(_ trigger: T) -> some View { sensoryFeedback(.selection, trigger: trigger) }
}
