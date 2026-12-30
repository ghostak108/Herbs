import SwiftUI

/// Start-Bühne „Lichtung“ (C54, Entwurf `Frontend/Design/c54-skizzen.html`, Pflanze aus H11d): Himmel in der Farbe des Zustands,
/// ein heller Lichthof hinter der Pflanze, zwei Hügel und vorn ein Hügel in Papierfarbe, auf dem der Topf steht und der ohne Kante
/// in die Aussage darunter übergeht. Gezeichnet wird in `PlantDrawing`, alles liegt in EINEM `Canvas`; Positionen sind fest, damit das Standbild stabil bleibt.
/// Rein dekorativ (für VoiceOver verborgen): Die Aussage steht als Text darunter.
/// Bewegung: Eine `TimelineView` (≤ 30 fps, nur während eines Zustandswechsels 60) reicht die Zeit `t` an die Zeichenfunktionen;
/// Blätter wiegen, die Pflanze atmet, alle 5-10 s eine sanfte Böe, Hügel driften, bei Hinweis/Handeln fällt ein Tropfen.
/// Zustandswechsel: Es gibt nur eine Zeichnung, `Shift` rechnet Himmel, Blattfarbe und Neigung vom alten zum neuen Zustand, je Blatt
/// etwas später. Erholt sich die Pflanze, federn die Blätter von unten nach oben auf und Lichtpunkte steigen.
/// `t == nil` = Standbild („Bewegung reduzieren“). Pausiert, wenn die Bühne nicht zu sehen, die App inaktiv oder Stromsparmodus an ist (`decorPause`).
struct PlantHero: View {
    typealias Look = PlantDrawing.Look

    let mood: HomeLevel
    /// Höhe von Statusleiste und Titelzeile: Die Pflanze bleibt darunter, der Himmel nicht.
    var topInset: CGFloat = 0
    /// Die Werte-Seite verdeckt die Bühne (iOS: Lage aus dem `StageScroller`).
    var covered = false
    /// Einrichtung: Die Pflanze steht still und bewegt sich nur, während der Zustand wechselt.
    var calm = false
    /// Nur auf Start (C80): Solange `isHanging` gilt, hängt die Pflanze grau und tief, danach richtet sie sich bis zu ihrem echten
    /// Zustand auf. Stand sie eben schon grau da, gehen beim Erscheinen nur Farbe und Haltung weich über.
    var rise: LaunchRise?
    /// Farbe des vorderen Hügels = Fläche darunter (Start: Papier, Einstellungen: Karte).
    var ground = HerbsColors.paper

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var paused = false
    @State private var shift: Shift?
    /// Kurz nach einem Zustandswechsel: volle Bildrate für das Aufrichten.
    @State private var lively = false
    /// Letzter Tipp (E2): Zeitpunkt und Stärke. Mehrfaches Tippen addiert nur bis `PlantDrawing.Kick.cap`, dann schwingt nichts weiter auf.
    @State private var tapAt: TimeInterval = 0
    @State private var tapStrength: CGFloat = 0
    @State private var tapCount = 0

    private var hanging: Bool { rise?.isHanging == true }
    private var halted: Bool { reduceMotion || covered || paused }
    private var resting: Bool { halted || calm && !lively }

    var body: some View {
        // Vor der Bildschleife lesen: Darin beobachtete SwiftUI den Merker bei jedem Bild neu (gemessen in C80).
        let hangs = hanging && !reduceMotion
        TimelineView(.animation(minimumInterval: lively ? 1.0 / 60 : 1.0 / 30, paused: resting)) { tl in
            let now = tl.date.timeIntervalSinceReferenceDate
            let t: CGFloat? = reduceMotion || calm ? nil : CGFloat(now)
            let kick = resting ? PlantDrawing.Kick.none : PlantDrawing.Kick(strength: tapStrength, age: CGFloat(now - tapAt))
            let change = hangs ? Shift(from: .unknown, to: mood, kind: .wake) : shift ?? Shift(from: mood, to: mood)
            let age = hangs ? 0 : resting ? CGFloat.infinity : max(0, CGFloat(now - change.at))
            let from = Look(change.from, dark: scheme == .dark, drop: change.kind == .wake ? Look.hang : nil), to = Look(change.to, dark: scheme == .dark)
            let pose = PlantDrawing.Pose(from: from, to: to, age: age, springs: to.drop < from.drop && change.kind != .tint,
                            // Beim Start nur, wenn wirklich alles gut ist: Lichtpunkte heißen „erholt“.
                            motes: change.kind == .wake ? change.to == .good || change.to == .settling : to.drop < from.drop && change.kind != .tint)
            let look = from.mixed(to, PlantDrawing.Pose.ease(age / 0.9))
            Canvas { ctx, size in
                let place = PlantDrawing.Ground(size: size, topInset: topInset)
                PlantDrawing.drawScene(ctx, place, look, t, self.ground)
                PlantDrawing.drawPlant(ctx, place, look, pose, t, kick)
                PlantDrawing.drawMotes(ctx, place, look, pose)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {      // nur Tippen, kein Ziehen: Wischen und Scrollen der Startseite bleiben unberührt
            let now = Date.timeIntervalSinceReferenceDate
            tapStrength = min(PlantDrawing.Kick.cap, PlantDrawing.Kick(strength: tapStrength, age: CGFloat(now - tapAt)).env + 1)
            tapAt = now
            tapCount += 1
        }
        .haptic(on: tapCount) { _, _ in .touch }
        .decorPause($paused)
        .onChange(of: mood, initial: true) { old, new in
            guard !hanging else { return }      // gilt erst mit dem Aufrichten
            if old == new, rise?.takeGrey() == true { start(Shift(from: .unknown, to: new, kind: .tint)) } else { start(Shift(from: old, to: new)) }
        }
        .onChange(of: hanging) { _, new in if !new { start(Shift(from: .unknown, to: mood, kind: .wake)) } }
        .task(id: shift?.at) {
            guard let at = shift?.at, at > 0 else { lively = false; return }
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled else { return }
            lively = false
            shift = nil      // fertig: Ab hier zählt nur noch der Zustand selbst
        }
        .accessibilityHidden(true)
    }

    private func start(_ new: Shift) {
        let still = new.from == new.to && new.kind != .wake || halted
        shift = new
        shift?.at = still ? 0 : Date.timeIntervalSinceReferenceDate
        if !still { lively = true }      // im selben Bild wie der Wechsel, sonst blitzt bei `calm` das Endbild auf
    }

    /// Mitte der Krone und Maßstab, für Schmuck um die Pflanze (Suchwellen der Einrichtung).
    static func crown(in size: CGSize, topInset: CGFloat) -> (center: CGPoint, scale: CGFloat) {
        let ground = PlantDrawing.Ground(size: size, topInset: topInset)
        return (CGPoint(x: size.width / 2, y: ground.y - 128 * ground.scale), ground.scale)
    }

    /// Ein Zustandswechsel. `at == 0`: längst vorbei, gleich das Endbild.
    private struct Shift {
        /// `wake`: Aufrichten beim Start aus tief hängend und grau. `tint`: nur weich umfärben.
        enum Kind { case change, wake, tint }
        let from: HomeLevel, to: HomeLevel
        var at: TimeInterval = 0
        var kind = Kind.change
    }

}

#Preview {
    VStack(spacing: 0) {
        ForEach([HomeLevel.good, .notice, .action, .unknown], id: \.self) { PlantHero(mood: $0) }
    }
}
