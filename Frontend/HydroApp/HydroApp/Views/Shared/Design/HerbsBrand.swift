import SwiftUI

/// Ein Blatt als Umriss von `base` nach `tip`; `width` = größte Breite (Teil der Länge). Mittelrippe inklusive.
/// Alle Koordinaten im Einheitsquadrat (0...1), `rect` skaliert.
nonisolated func herbsLeafPath(_ p: inout Path, rect: CGRect, base: CGPoint, tip: CGPoint, width: CGFloat) {
    func pt(_ q: CGPoint) -> CGPoint { CGPoint(x: rect.minX + q.x * rect.width, y: rect.minY + q.y * rect.height) }
    let d = CGPoint(x: tip.x - base.x, y: tip.y - base.y)
    let n = CGPoint(x: -d.y * width, y: d.x * width)
    func at(_ t: CGFloat, _ s: CGFloat) -> CGPoint { CGPoint(x: base.x + d.x * t + n.x * s, y: base.y + d.y * t + n.y * s) }
    p.move(to: pt(base))
    p.addCurve(to: pt(tip), control1: pt(at(0.2, 1)), control2: pt(at(0.75, 0.8)))
    p.addCurve(to: pt(base), control1: pt(at(0.75, -0.8)), control2: pt(at(0.2, -1)))
    p.closeSubpath()
    p.move(to: pt(at(0.12, 0))); p.addLine(to: pt(at(0.7, 0)))
}

/// Logo: zwei Blätter auf einem Stiel (Linienzeichnung wie in der Vorlage).
/// Die Werte beschreiben das Wachsen (`GrowingHerbsLogo`), ohne Angabe steht das fertige Logo.
nonisolated struct HerbsLogoShape: Shape {
    /// 0 = noch im Boden, 1 = ausgewachsen. Blätter dürfen kurz über 1 hinausfedern.
    var stem: CGFloat = 1
    var rightLeaf: CGFloat = 1
    var leftLeaf: CGFloat = 1
    /// Wippen in Grad: Beide Blätter heben (+) oder senken (−) sich.
    var sway: CGFloat = 0

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(stem, rightLeaf), AnimatablePair(leftLeaf, sway)) }
        set {
            stem = newValue.first.first; rightLeaf = newValue.first.second
            leftLeaf = newValue.second.first; sway = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let top = 1 - 0.38 * stem
        leaf(&p, rect: rect, base: CGPoint(x: 0.5, y: top), reach: CGSize(width: 0.38, height: -0.6), width: 0.34, grown: rightLeaf, lift: -1)
        leaf(&p, rect: rect, base: CGPoint(x: 0.42, y: 0.78), reach: CGSize(width: -0.32, height: -0.38), width: 0.42, grown: leftLeaf, lift: 1)
        // Ein Strich ohne Länge ergäbe wegen der runden Enden einen Punkt.
        if stem > 0.01 {
            p.move(to: CGPoint(x: rect.minX + 0.5 * rect.width, y: rect.minY + top * rect.height))
            p.addLine(to: CGPoint(x: rect.minX + 0.5 * rect.width, y: rect.maxY))
        }
        // Die Zeichnung (Blätter + Stiel) liegt gemessen 0,007 · Breite links der Mitte: so verschieben, dass ihre Hülle exakt mittig sitzt.
        return p.applying(CGAffineTransform(translationX: 0.007 * rect.width, y: 0))
    }

    /// Blatt, das aus seinem Ansatz wächst: erst schmal und tief hängend, dann breit und aufgerichtet. `lift` = Drehsinn fürs Anheben.
    private func leaf(_ p: inout Path, rect: CGRect, base: CGPoint, reach: CGSize, width: CGFloat, grown: CGFloat, lift: CGFloat) {
        guard grown > 0.01 else { return }
        let angle = (sway - 50 * (1 - grown)) * lift * .pi / 180
        let tip = CGPoint(x: base.x + grown * (reach.width * cos(angle) - reach.height * sin(angle)),
                          y: base.y + grown * (reach.width * sin(angle) + reach.height * cos(angle)))
        herbsLeafPath(&p, rect: rect, base: base, tip: tip, width: width * (0.4 + 0.6 * min(grown, 1)))
    }
}

/// Blatt-Logo; `size` = Höhe (Breite folgt).
struct HerbsLogo: View {
    var size: CGFloat = 72
    var color: Color = HerbsColors.cream

    var body: some View {
        HerbsLogoShape()
            .stroke(color, style: StrokeStyle(lineWidth: max(size / 16, 2), lineCap: .round, lineJoin: .round))
            .frame(width: size * 0.9, height: size)
            .accessibilityHidden(true)
    }
}

/// Logo der Titelseite: Der Stiel wächst aus dem Boden, die Blätter klappen auf, danach wippen sie ab und zu.
/// Bei „Bewegung reduzieren“ steht es still, im Hintergrund und im Stromsparmodus ruht das Wippen.
struct GrowingHerbsLogo: View {
    var size: CGFloat = 72
    var color: Color = HerbsColors.cream

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stem: CGFloat = 0
    @State private var rightLeaf: CGFloat = 0
    @State private var leftLeaf: CGFloat = 0
    @State private var sway: CGFloat = 0
    @State private var paused = false

    var body: some View {
        HerbsLogoShape(stem: reduceMotion ? 1 : stem, rightLeaf: reduceMotion ? 1 : rightLeaf,
                       leftLeaf: reduceMotion ? 1 : leftLeaf, sway: reduceMotion ? 0 : sway)
            .stroke(color, style: StrokeStyle(lineWidth: max(size / 16, 2), lineCap: .round, lineJoin: .round))
            .frame(width: size * 0.9, height: size)
            .accessibilityHidden(true)
            .decorPause($paused)
            .onAppear {
                // Kurz warten, bis die Abdeckung steht, sonst wächst das Logo ungesehen.
                withAnimation(.easeOut(duration: 0.5).delay(0.3)) { stem = 1 }
                withAnimation(.spring(duration: 0.75, bounce: 0.35).delay(0.6)) { rightLeaf = 1 }
                withAnimation(.spring(duration: 0.75, bounce: 0.35).delay(0.8)) { leftLeaf = 1 }
            }
            .task(id: paused || reduceMotion) {
                guard !paused, !reduceMotion else { return }
                do {
                    try await Task.sleep(for: .seconds(4))
                    while true {
                        withAnimation(.easeInOut(duration: 0.25)) { sway = -9 }
                        try await Task.sleep(for: .seconds(0.25))
                        withAnimation(.easeInOut(duration: 0.3)) { sway = 11 }
                        try await Task.sleep(for: .seconds(0.3))
                        withAnimation(.spring(duration: 0.7, bounce: 0.45)) { sway = 0 }
                        try await Task.sleep(for: .seconds(3.5))
                    }
                } catch { sway = 0 }
            }
    }
}

/// Wortmarke „HERBS“ (System-Serif), optional mit gesperrter Zeile darunter.
struct HerbsWordmark: View {
    var tagline: String?
    var color: Color = HerbsColors.cream
    /// `false`: Untertitel in normaler Schreibung (besser lesbar als gesperrte Versalien, A7).
    var uppercaseTagline = true

    var body: some View {
        VStack(spacing: 14) {
            // `kerning` hängt auch hinter dem letzten Buchstaben Abstand an; links gleich viel Platz lassen, sonst sitzt der Text zu weit links.
            Text("HERBS").font(.herbsWordmark).kerning(3).padding(.leading, 3).foregroundStyle(color)
                .accessibilityLabel("Herbs").accessibilityAddTraits(.isHeader)
            if let tagline {
                if uppercaseTagline {
                    Text(tagline.uppercased()).font(.herbsOverline).kerning(2).padding(.leading, 2).multilineTextAlignment(.center)
                        .foregroundStyle(color)
                } else {
                    Text(tagline).font(.callout).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        .multilineTextAlignment(.center).foregroundStyle(color)
                }
            }
        }
    }
}
