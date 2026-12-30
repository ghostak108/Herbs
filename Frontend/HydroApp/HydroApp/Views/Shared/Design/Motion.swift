import SwiftUI

/// Kleine, wiederverwendbare Animationsbausteine. Alle respektieren „Bewegung reduzieren“
/// (`accessibilityReduceMotion`): dann ohne Bewegung, Zustand bleibt über Symbol + Wort + Farbe lesbar.

private struct RollingNumber<V: Equatable>: ViewModifier {
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.decorResting) private var resting

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion || resting ? .identity : .numericText())
            .animation(reduceMotion || resting ? nil : .smooth(duration: 0.5), value: value)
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

/// Zustandswechsel in Worten: erst blendet der alte Inhalt aus, dann kommt der neue. Überblendet lägen beide kurz unlesbar übereinander.
/// `key` nennt, was als Wechsel zählt; ändert sich nur der Rest (z. B. die Restzeit), steht der neue Wert sofort da. Unterbrechbar:
/// Ein neuer Wechsel bricht den alten ab. Bei „Bewegung reduzieren“ springt alles in einem Bild.
struct SwapChange<Value: Equatable, Key: Equatable, Content: View>: View {
    let value: Value
    let key: (Value) -> Key
    @ViewBuilder let content: (Value, SwapFade) -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Value?
    @State private var hidden = false

    var body: some View {
        content(current, SwapFade(hidden: hidden))
            .onChange(of: value) { old, new in
                // Der alte Stand bleibt stehen, bis er ausgeblendet ist.
                if key(old) != key(new), !reduceMotion, shown == nil { shown = old }
            }
            .task(id: key(value)) {
                guard shown != nil else { return }
                withAnimation(.easeIn(duration: 0.12)) { hidden = true }
                try? await Task.sleep(for: .seconds(0.13))
                guard !Task.isCancelled else { return }
                shown = nil
                withAnimation(.smooth(duration: 0.3)) { hidden = false }
            }
    }

    private var current: Value { shown ?? value }
}

/// Deckkraft für alles, was in `SwapChange` wechselt; Flächen und Rahmen bleiben ohne sie stehen.
struct SwapFade: ViewModifier {
    let hidden: Bool
    func body(content: Content) -> some View { content.opacity(hidden ? 0 : 1) }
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
                .padding(-12)      // Beschriftungen ragen über das Diagramm hinaus: Zahlen der Skala oben und unten, „heute“ rechts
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

/// Meldet, wann Dauerbewegung (Bühne, Wasserband) ruhen soll: App nicht aktiv, Stromsparmodus oder aus dem Bild gescrollt.
/// Das Bild bleibt dabei stehen. Die Sichtbarkeit gibt es nur in einer SwiftUI-`ScrollView`; im `StageScroller`
/// (UIKit) kommt sie nicht an, dort meldet `HomeView` die Lage selbst.
private struct DecorPause: ViewModifier {
    @Binding var paused: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = true
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    func body(content: Content) -> some View {
        content
            .onScrollVisibilityChange(threshold: 0.02) { visible = $0 }
            .task {
                lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                for await _ in NotificationCenter.default.notifications(named: .NSProcessInfoPowerStateDidChange).map({ _ in }) {
                    lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                }
            }
            .onChange(of: scenePhase != .active || lowPower || !visible, initial: true) { _, new in paused = new }
    }
}

extension AnyTransition {
    /// Texte tauschen: erst der alte aus, dann der neue ein, nie beide übereinander.
    static func swap(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .identity : .asymmetric(insertion: .opacity.animation(.smooth(duration: 0.3).delay(0.13)),
                                               removal: .opacity.animation(.easeIn(duration: 0.12)))
    }
}

extension EnvironmentValues {
    /// Schmuckbewegung in diesem Bereich ruht (Symbole, rollende Zahlen). Gesetzt von `HomeView` für die Werte-Karten.
    @Entry var decorResting = false
    /// Willkommen oder die Einrichtung verdeckt die App: Das Aufrichten auf Start wartet so lange.
    @Entry var firstRunCovers = false
}

extension View {
    /// Setzt `paused`, solange Dauerbewegung ruhen soll (inaktiv, Stromsparmodus, nicht im Bild).
    func decorPause(_ paused: Binding<Bool>) -> some View { modifier(DecorPause(paused: paused)) }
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
}
