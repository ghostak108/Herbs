import SwiftUI

/// Zeichnung eines Krauts im Stil der Pflanze auf Start: dunkle Kontur, linke Blatthälfte heller, helle Mittelrippe.
/// Nur Schmuck, den Namen nennt immer der Text daneben.
struct HerbDrawing: View {
    let herb: Herb?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if let herb {
            let marks = HerbArt.marks[herb] ?? [], dark = scheme == .dark
            Canvas { context, size in
                let scale = min(size.width, size.height) / 100
                context.translateBy(x: (size.width - 100 * scale) / 2, y: (size.height - 100 * scale) / 2)
                context.scaleBy(x: scale, y: scale)
                for mark in marks {
                    let shading = GraphicsContext.Shading.color(mark.ink.color(dark: dark))
                    if let width = mark.width {
                        context.stroke(mark.path, with: shading, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                    } else {
                        context.fill(mark.path, with: shading)
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .accessibilityHidden(true)
        } else {
            // Kraut aus einer neueren App-Version.
            HerbsLogoShape()
                .stroke(HydroColors.brand, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .aspectRatio(0.9, contentMode: .fit)
                .padding(8)
                .accessibilityHidden(true)
        }
    }
}

/// Zeichnung auf einer zartgrünen Scheibe (Liste, leerer Zustand, Ändern).
struct HerbDisc: View {
    let herb: Herb?
    let size: CGFloat

    var body: some View {
        HerbDrawing(herb: herb)
            .padding(size * 0.08)
            .frame(width: size, height: size)
            .background(HydroColors.green.opacity(0.13), in: Circle())
    }
}

/// Baupläne der sechs Kräuter auf 100 × 100 Punkten, einmal gerechnet. Alle nutzen dasselbe Blatt mit anderen Maßen.
nonisolated private enum HerbArt {
    /// Farbtöne der gesunden Blätter aus `PlantHero.Look`.
    enum Ink: Sendable {
        case leaf(Int), light(Int), thread(Int), outline, stem

        func color(dark: Bool) -> Color {
            switch self {
            case .leaf(let i): Self.rgb([0x4CAF60, 0x2E8A4A, 0x3E9A55][i % 3])
            case .light(let i): Self.rgb([0x7CCB84, 0x5BB36A, 0x6DC27A][i % 3])
            // Feine Fäden (Dill): Im Dunkeln hilft die Kontur nicht, da braucht es den helleren Ton.
            case .thread(let i): dark ? Ink.light(i).color(dark: dark) : Ink.leaf(i).color(dark: dark)
            case .outline: Self.rgb(dark ? 0x08170F : 0x14301F)
            // Im Dunkeln verschwände ein dunkler Stiel auf der Karte.
            case .stem: Self.rgb(dark ? 0x8FBF98 : 0x14301F)
            }
        }

        private static func rgb(_ hex: UInt32) -> Color {
            Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
        }
    }

    /// Ein Pinselstrich; ohne `width` gefüllt.
    struct Mark: Sendable {
        let path: Path
        let ink: Ink
        var width: CGFloat?
    }

    static let marks: [Herb: [Mark]] = Dictionary(uniqueKeysWithValues: Herb.allCases.map { ($0, draw($0)) })

    private static func draw(_ herb: Herb) -> [Mark] {
        switch herb {
        case .basil: basil()
        case .peppermint: peppermint()
        case .rosemary: rosemary()
        case .thyme: thyme()
        case .dill: dill()
        case .oregano: oregano()
        }
    }

    // MARK: Bausteine

    /// Blattform: `peak` = Stelle der größten Breite, `round` klein = bauchig, `teeth` = Zacken je Seite.
    struct Leaf {
        var peak: CGFloat = 0.42, round: CGFloat = 0.7, teeth = 0, line: CGFloat = 1.5, rib = true
    }

    /// Punkt auf einem gebogenen Stiel mit Richtung in Grad (0 = nach oben, positiv = nach rechts).
    struct Curve {
        let a: CGPoint, b: CGPoint, c: CGPoint

        init(_ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat, _ cx: CGFloat, _ cy: CGFloat) {
            (a, b, c) = (CGPoint(x: ax, y: ay), CGPoint(x: bx, y: by), CGPoint(x: cx, y: cy))
        }

        var path: Path { Path { $0.move(to: a); $0.addQuadCurve(to: c, control: b) } }

        func point(_ t: CGFloat) -> CGPoint {
            let u = 1 - t
            let ka = u * u, kb = 2 * u * t, kc = t * t
            return CGPoint(x: ka * a.x + kb * b.x + kc * c.x, y: ka * a.y + kb * b.y + kc * c.y)
        }

        func angle(_ t: CGFloat) -> CGFloat {
            let u = 1 - t
            let dx = u * (b.x - a.x) + t * (c.x - b.x), dy = u * (b.y - a.y) + t * (c.y - b.y)
            return atan2(dx, -dy) * 180 / .pi
        }
    }

    private static func ahead(_ p: CGPoint, _ degrees: CGFloat, _ length: CGFloat) -> CGPoint {
        let r = degrees * .pi / 180
        return CGPoint(x: p.x + sin(r) * length, y: p.y - cos(r) * length)
    }

    private static func line(_ a: CGPoint, _ b: CGPoint) -> Path { Path { $0.move(to: a); $0.addLine(to: b) } }

    private static func stem(_ path: Path, _ width: CGFloat) -> Mark { Mark(path: path, ink: .stem, width: width) }

    private static func leaf(_ base: CGPoint, _ degrees: CGFloat, _ length: CGFloat, _ width: CGFloat, _ tone: Int, _ look: Leaf) -> [Mark] {
        let steps = look.teeth > 0 ? look.teeth * 2 : 22
        let bend = log(0.5) / log(look.peak)
        func edge(_ side: CGFloat) -> [CGPoint] {
            (0...steps).map { i in
                let t = CGFloat(i) / CGFloat(steps)
                var half = width / 2 * pow(max(0, sin(.pi * pow(t, bend))), look.round)
                if look.teeth > 0, i % 2 == 1 { half *= 0.86 }
                return ahead(ahead(base, degrees, length * t), degrees + 90, half * side)
            }
        }
        let left = edge(-1)
        let whole = Path { $0.addLines(left + edge(1).reversed()); $0.closeSubpath() }
        let half = Path { $0.addLines(left); $0.closeSubpath() }
        var marks = [Mark(path: whole, ink: .leaf(tone)), Mark(path: half, ink: .light(tone)), Mark(path: whole, ink: .outline, width: look.line)]
        if look.rib {
            let rib = line(ahead(base, degrees, length * 0.1), ahead(base, degrees, length * 0.78))
            marks.append(Mark(path: rib, ink: .light(tone), width: look.line))
        }
        return marks
    }

    /// Stiel mit Blattpaaren von unten nach oben und einem Blatt an der Spitze.
    private static func twig(_ curve: Curve, pairs: Int, from start: CGFloat, stem width: CGFloat, look: Leaf, tip: CGSize,
                             leaf shape: (_ t: CGFloat) -> (angle: CGFloat, size: CGSize)) -> [Mark] {
        var marks = [stem(curve.path, width)]
        for i in 1...pairs {
            let t = start + (1 - start) * CGFloat(i) / CGFloat(pairs)
            let (angle, size) = shape(t)
            for (n, side) in [CGFloat(-1), 1].enumerated() {
                marks += leaf(curve.point(t), curve.angle(t) + side * angle, size.height, size.width, i + n, look)
            }
        }
        return marks + leaf(ahead(curve.point(1), curve.angle(1), -1), curve.angle(1), tip.height, tip.width, 0, look)
    }

    // MARK: Die sechs Kräuter

    /// Wenige große, bauchige Blätter.
    private static func basil() -> [Mark] {
        let look = Leaf(peak: 0.4, round: 0.62)
        let leaves: [(y: CGFloat, angle: CGFloat, length: CGFloat, width: CGFloat, tone: Int)] = [
            (74, -74, 38, 29, 1), (74, 74, 38, 29, 2), (56, -50, 37, 28, 0), (56, 50, 37, 28, 1), (40, -16, 33, 23, 2), (41, 20, 30, 21, 0)]
        return [stem(line(CGPoint(x: 50, y: 96), CGPoint(x: 50, y: 34)), 2.4)]
            + leaves.flatMap { leaf(CGPoint(x: 50, y: $0.y), $0.angle, $0.length, $0.width, $0.tone, look) }
    }

    /// Gezackte, spitze Paare.
    private static func peppermint() -> [Mark] {
        let look = Leaf(peak: 0.36, round: 0.68, teeth: 8), top = Leaf(peak: 0.36, round: 0.68, teeth: 6)
        var marks = [stem(line(CGPoint(x: 50, y: 97), CGPoint(x: 50, y: 26)), 2.4)]
        let pairs: [(y: CGFloat, length: CGFloat, width: CGFloat)] = [(78, 37, 22), (57, 33, 20), (39, 25, 15)]
        for (i, p) in pairs.enumerated() {
            let base = CGPoint(x: 50, y: p.y), angle = 62 - CGFloat(i) * 8
            marks += leaf(base, -angle, p.length, p.width, i, look) + leaf(base, angle, p.length, p.width, i + 1, look)
        }
        let tip = CGPoint(x: 50, y: 32)
        return marks + leaf(tip, -14, 20, 11, 1, top) + leaf(tip, 12, 23, 12, 0, top)
    }

    /// Schmale Nadeln an drei Trieben.
    private static func rosemary() -> [Mark] {
        let look = Leaf(peak: 0.55, round: 0.3, line: 1, rib: false)
        let twigs = [(Curve(46, 97, 32, 74, 22, 40), 8), (Curve(54, 97, 68, 76, 79, 44), 8), (Curve(50, 97, 50, 60, 50, 20), 11)]
        return twigs.flatMap { curve, pairs in
            twig(curve, pairs: pairs, from: 0.14, stem: 3, look: look, tip: CGSize(width: 3.6, height: 13)) { t in
                (58 - 26 * t, CGSize(width: 3.6, height: 19 - 7 * t))
            }
        }
    }

    /// Winzige runde Paare an fünf dünnen Trieben.
    private static func thyme() -> [Mark] {
        let look = Leaf(peak: 0.5, round: 0.6, line: 1, rib: false)
        let twigs = [(Curve(48, 96, 30, 80, 12, 52), 6), (Curve(52, 96, 72, 82, 89, 55), 6), (Curve(49, 96, 38, 60, 31, 24), 8),
                     (Curve(51, 96, 62, 62, 70, 27), 8), (Curve(50, 96, 50, 60, 51, 12), 9)]
        return twigs.flatMap { curve, pairs in
            twig(curve, pairs: pairs, from: 0.2, stem: 1.7, look: look, tip: CGSize(width: 5, height: 7)) { t in
                (62, CGSize(width: 5.6, height: 9.5 - 2.5 * t))
            }
        }
    }

    /// Runde Paare, dichter und größer als beim Thymian.
    private static func oregano() -> [Mark] {
        let look = Leaf(peak: 0.45, round: 0.55, line: 1.3)
        let twigs: [(Curve, Int, CGFloat)] = [(Curve(48, 96, 36, 74, 24, 48), 4, 16), (Curve(52, 96, 64, 76, 77, 50), 4, 16), (Curve(50, 97, 50, 60, 50, 24), 5, 20)]
        return twigs.flatMap { curve, pairs, size in
            twig(curve, pairs: pairs, from: 0.24, stem: 2.2, look: look, tip: CGSize(width: size * 0.46, height: size * 0.62)) { t in
                let length = size * (1.05 - 0.4 * t)
                return (68 - 16 * t, CGSize(width: length * 0.74, height: length))
            }
        }
    }

    /// Gefiederte Wedel. Erst alle Konturen, dann alle Farben: So laufen die feinen Fäden ohne Striche ineinander.
    private static func dill() -> [Mark] {
        var under: [Mark] = [], over: [Mark] = []
        func strand(_ path: Path, _ ink: Ink, _ width: CGFloat) {
            under.append(Mark(path: path, ink: .outline, width: width + 1.1))
            over.append(Mark(path: path, ink: ink, width: width))
        }
        let fronds: [(Curve, Int, CGFloat)] = [(Curve(48, 97, 36, 76, 14, 54), 3, 22), (Curve(52, 97, 64, 76, 86, 54), 3, 22), (Curve(50, 97, 50, 60, 50, 24), 4, 25)]
        for (curve, pairs, size) in fronds {
            strand(curve.path, .thread(1), 2)
            for i in 0...pairs {
                let t = 0.4 + 0.6 * CGFloat(i) / CGFloat(pairs), base = curve.point(t), length = size * (1.25 - 0.75 * t)
                for side in i == pairs ? [CGFloat(0)] : [-1, 1] {
                    let angle = curve.angle(t) + side * 50
                    let ink: Ink = side < 0 ? .light(i) : .thread(side > 0 ? i + 1 : i)
                    strand(line(base, ahead(base, angle, length)), ink, 1)
                    for along in [CGFloat(0.35), 0.6, 0.82] {
                        let from = ahead(base, angle, length * along)
                        for turn in [CGFloat(-34), 34] { strand(line(from, ahead(from, angle + turn, length * 0.34)), ink, 0.9) }
                    }
                }
            }
        }
        return under + over
    }
}

#Preview("Sechs Kräuter") {
    LazyVGrid(columns: [GridItem(), GridItem()]) {
        ForEach(Herb.allCases) { herb in
            VStack { HerbDrawing(herb: herb).frame(width: 140); Text(herb.name).herbsCardTitleStyle() }
        }
    }
    .padding()
    .background(HydroColors.card)
}
