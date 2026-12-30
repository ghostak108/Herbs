import SwiftUI

/// Merkt sich, wo der Finger auf einem Knopf aufsetzte (global), ohne Finger (VoiceOver, Tastatur) dessen Mitte.
/// Ausgelöst wird weiter vom Knopf, so behält er Druckantwort und Bedienungshilfen. Geste und Knopf melden sich in wechselnder
/// Reihenfolge: Den Ort erst nach der Knopfaktion lesen (`Task`).
private struct TracksTouch: ViewModifier {
    @Binding var point: CGPoint

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { point = CGPoint(x: $0.midX, y: $0.midY) }
            .simultaneousGesture(DragGesture(minimumDistance: 0, coordinateSpace: .global).onChanged { point = $0.startLocation })
    }
}

extension View {
    func tracksTouch(_ point: Binding<CGPoint>) -> some View { modifier(TracksTouch(point: point)) }
}

/// Ganze Fläche mit rundem Loch um `origin`, mit der Even-odd-Regel zu füllen. `progress` 0 = kein Loch, 1 = alles frei.
nonisolated struct RevealHole: Shape {
    let origin: CGPoint
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        guard progress > 0 else { return path }
        let radius = WelcomeRules.revealRadius(from: origin, in: rect.size) * progress
        path.addEllipse(in: CGRect(x: origin.x - radius, y: origin.y - radius, width: radius * 2, height: radius * 2))
        return path
    }
}

#if os(iOS)
/// Ende der Einrichtung (C80): Vom Finger auf „Los geht’s“ öffnet sich ein Kreis zur Startseite, ein paar Blätter fliegen mit.
/// Über der App liegt dafür kurz ein Standbild der Einrichtung; die echte schließt darunter ohne eigene Animation. So bleibt die
/// Abdeckung undurchsichtig (die App zeichnet dahinter nicht mit) und nach dem Kreis liegt keine Maske auf der App.
@MainActor @Observable
final class SetupReveal {
    private(set) var still: UIView?
    private(set) var origin = CGPoint.zero
    private(set) var hole: CGFloat = 0
    private(set) var leaves: CGFloat = 0
    /// Zählt die Kreise, für die Haptik.
    private(set) var count = 0
    var isRunning: Bool { still != nil || leaves > 0 }

    /// `false`, wenn kein Standbild zu bekommen ist; dann schließt die Einrichtung wie sonst.
    func open(from point: CGPoint, close: @escaping () -> Void) -> Bool {
        guard !isRunning else { return true }
        let window = UIApplication.shared.connectedScenes.filter { $0.activationState == .foregroundActive }
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard let picture = window?.snapshotView(afterScreenUpdates: false) else { return false }
        (origin, hole, still) = (point, 0, picture)
        count += 1
        Task {
            // Erst liegt das Standbild, dann geht die Einrichtung, dann beginnt der Kreis: Dazwischen blitzt nichts auf.
            try? await Task.sleep(for: .seconds(0.05))
            var quiet = Transaction(); quiet.disablesAnimations = true
            withTransaction(quiet) { close() }
            try? await Task.sleep(for: .seconds(0.05))
            withAnimation(.easeInOut(duration: 0.65), completionCriteria: .removed) { hole = 1 } completion: { self.still = nil }
            withAnimation(.linear(duration: 1.1), completionCriteria: .removed) { leaves = 1 } completion: { self.leaves = 0 }
        }
        return true
    }
}

struct SetupRevealOverlay: View {
    let reveal: SetupReveal

    var body: some View {
        ZStack {
            if let still = reveal.still {
                Still(view: still)
                    .mask { RevealHole(origin: reveal.origin, progress: reveal.hole).fill(style: FillStyle(eoFill: true)) }
            }
            LeafBurst(origin: reveal.origin, progress: reveal.leaves)
        }
        .ignoresSafeArea()
        .allowsHitTesting(reveal.still != nil)
        .accessibilityHidden(true)
    }

    private struct Still: UIViewRepresentable {
        let view: UIView
        func makeUIView(context: Context) -> UIView { view }
        func updateUIView(_ view: UIView, context: Context) {}
    }
}

/// Acht Blätter, die vom Finger wegfliegen, sich drehen und ausblenden. Alles aus `progress` (0…1) gerechnet, kein Zeitgeber.
private struct LeafBurst: View, @MainActor Animatable {
    let origin: CGPoint
    var progress: CGFloat
    var animatableData: CGFloat { get { progress } set { progress = newValue } }

    private static let leaf: Path = {
        var p = Path()
        herbsLeafPath(&p, rect: CGRect(x: -16, y: -22, width: 32, height: 44), base: CGPoint(x: 0.5, y: 1), tip: CGPoint(x: 0.5, y: 0), width: 0.5)
        return p
    }()

    var body: some View {
        let look = PlantHero.Look(.good, dark: false)
        Canvas { ctx, size in
            guard progress > 0, progress < 1 else { return }
            for i in 0..<8 {
                let f = CGFloat(i)
                // Fächer nach oben: Unter dem Knopf ist kaum Platz. Weite und Drehung je Blatt verschieden.
                let angle = (-168 + f * 22.3 + 7 * sin(f * 2.4)) * .pi / 180
                let reach = size.width * (0.95 + 0.25 * sin(f * 1.9 + 1))
                let out = 1 - pow(1 - progress, 2)      // schnell los, dann ausrollen
                let x = origin.x + cos(angle) * reach * out, y = origin.y + sin(angle) * reach * 1.35 * out + 90 * progress * progress
                var c = ctx
                c.opacity = Double(min(1, progress * 12) * min(1, (1 - progress) / 0.5))
                c.translateBy(x: x, y: y)
                c.rotate(by: .radians(angle + .pi / 2 + (i % 2 == 0 ? 1 : -1) * 2.2 * out))
                let s = 1.0 + 0.22 * sin(f * 2.7); c.scaleBy(x: s, y: s)
                let tone = look.leaves[i % 3]
                c.fill(Self.leaf, with: .color(tone.0.color))
                c.stroke(Self.leaf, with: .color(look.line.color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
#endif
