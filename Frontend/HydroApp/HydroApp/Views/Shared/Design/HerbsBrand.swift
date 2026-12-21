import SwiftUI

/// Ein Blatt als Umriss von `base` nach `tip`; `width` = größte Breite (Teil der Länge). Mittelrippe inklusive.
/// Alle Koordinaten im Einheitsquadrat (0...1), `rect` skaliert.
func herbsLeafPath(_ p: inout Path, rect: CGRect, base: CGPoint, tip: CGPoint, width: CGFloat) {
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
struct HerbsLogoShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        herbsLeafPath(&p, rect: rect, base: CGPoint(x: 0.5, y: 0.62), tip: CGPoint(x: 0.88, y: 0.02), width: 0.34)
        herbsLeafPath(&p, rect: rect, base: CGPoint(x: 0.42, y: 0.78), tip: CGPoint(x: 0.1, y: 0.4), width: 0.42)
        p.move(to: CGPoint(x: rect.minX + 0.5 * rect.width, y: rect.minY + 0.62 * rect.height))
        p.addLine(to: CGPoint(x: rect.minX + 0.5 * rect.width, y: rect.maxY))
        // Die Zeichnung (Blätter + Stiel) liegt gemessen 0,007 · Breite links der Mitte: so verschieben, dass ihre Hülle exakt mittig sitzt.
        return p.applying(CGAffineTransform(translationX: 0.007 * rect.width, y: 0))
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
