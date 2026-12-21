import SwiftUI

/// Start-Bühne (Entwurf `Frontend/Design/h11d-startbuehne.md`): eine randlose Fläche, deren Verlauf mit dem Zustand die
/// Farbe wechselt, mit Dekor (Wellen, Blattsilhouetten, Zweige, Punkte, Funkeln oder Tropfen) und einer buschigen
/// Handstrich-Pflanze im zweifarbigen Topf. Alles liegt in EINEM `Canvas` und nutzt die Maßeinheiten der Skizze
/// (Dekor 220 × 300, Pflanze 230 × 240); Positionen sind fest, damit das Standbild stabil bleibt.
/// Rein dekorativ (für VoiceOver verborgen): Die Aussage steht als Text im Kärtchen darunter.
/// Bewegung (H11c2): Eine `TimelineView` (≤ 30 fps) reicht die Zeit `t` an die Zeichenfunktionen; Blätter wiegen, die Pflanze atmet,
/// ruhige Lichtpunkte schimmern, alle 5-10 s zieht eine sanfte Böe durch die Pflanze, Wellen driften, bei Hinweis/Handeln fällt ein Tropfen. `t == nil` = Standbild („Bewegung reduzieren“).
/// Sie pausiert, sobald die Bühne aus dem Bild gescrollt ist oder die App nicht aktiv ist; Stimmungswechsel blenden alles über.
struct PlantHero: View {
    let mood: HomeLevel
    /// Platz unter dem Topf für das Kärtchen, das den unteren Rand der Bühne überlappt.
    var bottomReserve: CGFloat = 44

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene
    @State private var visible = true
    /// Beim Stimmungswechsel liegt die alte Bühne unter der neuen, die über `blend` einblendet.
    @State private var previous: HomeLevel?
    @State private var blend: Double = 1
    /// Letzter Tipp (E2): Zeitpunkt und Stärke. Mehrfaches Tippen addiert nur bis `Kick.cap`, dann schwingt nichts weiter auf.
    @State private var tapAt: TimeInterval = 0
    @State private var tapStrength: CGFloat = 0
    @State private var tapCount = 0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || !visible || scene != .active)) { tl in
            let now = tl.date.timeIntervalSinceReferenceDate
            let t: CGFloat? = reduceMotion ? nil : CGFloat(now)
            let kick = reduceMotion ? Kick.none : Kick(strength: tapStrength, age: CGFloat(now - tapAt))
            ZStack {
                if let previous { stage(previous, t, kick) }
                stage(mood, t, kick).opacity(previous == nil ? 1 : blend)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {      // nur Tippen, kein Ziehen: Wischen und Scrollen der Startseite bleiben unberührt
            let now = Date.timeIntervalSinceReferenceDate
            tapStrength = min(Kick.cap, Kick(strength: tapStrength, age: CGFloat(now - tapAt)).env + 1)
            tapAt = now
            tapCount += 1
        }
        .sensoryFeedback(.impact(weight: .light), trigger: tapCount)
        .modifier(VisibilityTracker(visible: $visible))
        .onChange(of: mood) { old, _ in
            guard !reduceMotion else { previous = nil; return }
            previous = old; blend = 0
            withAnimation(.smooth(duration: 0.6)) { blend = 1 } completion: { previous = nil }
        }
        .accessibilityHidden(true)
    }

    private func stage(_ m: HomeLevel, _ t: CGFloat?, _ kick: Kick) -> some View {
        let look = Look(m, dark: scheme == .dark)
        return LinearGradient(colors: look.sky, startPoint: .top, endPoint: .bottom)
            .overlay {
                Canvas { ctx, size in
                    Self.drawDecor(ctx, size, look, t)
                    Self.drawPlant(ctx, size, look, reserve: bottomReserve, t, kick)
                }
            }
    }

    /// Sanfte Böe 0…1 (E1): je 8-s-Fenster eine Böe von 3 s Dauer mit gesetztem, aber unregelmäßigem Start
    /// (Abstand 5,5-10,5 s). Rein aus `t` berechnet, kein zweiter Zeitgeber; ohne Zeit (Standbild) 0.
    private static func gust(_ t: CGFloat?) -> CGFloat {
        guard let t else { return 0 }
        let n = (t / 8).rounded(.down)
        let jitter = (sin(n * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1)
        let u = (t - n * 8 - abs(jitter) * 2.5) / 3
        guard u > 0, u < 1 else { return 0 }
        let e = sin(.pi * u)
        return e * e
    }

    /// Gedämpfter Schwung nach einem Tipp (E2): Hüllkurve 1 → 0 in etwa 1,5 s, Schwingung mit Periode 0,6 s und Phase je Blatt.
    /// Rein aus „Zeit seit Tipp“ berechnet. `Kick.none` (Standbild bei „Bewegung reduzieren“) ergibt überall 0.
    private struct Kick {
        static let cap: CGFloat = 1.6
        static let none = Kick(strength: 0, age: 0)
        let strength: CGFloat
        let age: CGFloat
        var env: CGFloat { age < 0 || age > 1.5 ? 0 : strength * pow(1 - age / 1.5, 2) }
        func osc(_ phase: CGFloat) -> CGFloat { env == 0 ? 0 : env * sin(2 * .pi * age / 0.6 - phase) }
    }

    /// Sinus mit Periode (s) und Phase; ohne Zeit (Standbild) 0.
    private static func wave(_ t: CGFloat?, _ period: CGFloat, _ phase: CGFloat = 0) -> CGFloat {
        guard let t else { return 0 }
        return sin(2 * .pi * t / period + phase)
    }

    /// Ab iOS 18 meldet die Bühne, ob sie noch im Bild ist; davor läuft die Bewegung weiter (wenig Last).
    private struct VisibilityTracker: ViewModifier {
        @Binding var visible: Bool
        func body(content: Content) -> some View {
            if #available(iOS 18, macOS 15, *) { content.onScrollVisibilityChange(threshold: 0.02) { visible = $0 } } else { content }
        }
    }

    // MARK: Hintergrunddekor

    private static func drawDecor(_ ctx: GraphicsContext, _ size: CGSize, _ look: Look, _ t: CGFloat?) {
        let k = max(size.width / 220, size.height / 300)      // „slice“: füllt die Fläche, Rand wird angeschnitten
        var c = ctx
        c.translateBy(x: (size.width - 220 * k) / 2, y: (size.height - 300 * k) / 2)
        c.scaleBy(x: k, y: k)

        // Drei Wellenschichten (Flächen) plus eine helle Welle. Je 12 Zahlen: Start, 2 Kontrollpunkte, Mitte, Kontrollpunkt, Ende.
        let waves: [([CGFloat], CGFloat, Color)] = [
            ([-10, 120, 40, 70, 90, 150, 140, 100, 210, 60, 240, 90], 320, look.shine),
            ([-10, 170, 50, 130, 100, 200, 160, 160, 215, 140, 240, 150], 320, look.tint(0)),
            ([-10, 240, 60, 214, 120, 262, 180, 232, 225, 226, 240, 230], 310, look.tint(1)),
        ]
        for (wi, (v, bottom, color)) in waves.enumerated() {
            let f = CGFloat(wi)
            var w = c   // Wellen driften sehr langsam (Rand ±10 Einheiten reicht für ±6)
            w.translateBy(x: 6 * wave(t, 23 + f * 5, f * 2.1), y: 2.5 * wave(t, 17 + f * 4, f * 1.4))
            func pt(_ i: Int) -> CGPoint { CGPoint(x: v[2 * i], y: v[2 * i + 1]) }
            var p = Path()
            p.move(to: pt(0))
            p.addCurve(to: pt(3), control1: pt(1), control2: pt(2))
            // „S“-Kurve: erster Kontrollpunkt = Spiegelung des letzten an der Mitte.
            p.addCurve(to: pt(5), control1: CGPoint(x: 2 * pt(3).x - pt(2).x, y: 2 * pt(3).y - pt(2).y), control2: pt(4))
            p.addLine(to: CGPoint(x: 240, y: bottom)); p.addLine(to: CGPoint(x: -10, y: bottom)); p.closeSubpath()
            w.fill(p, with: .color(color))
        }

        // Große Blattsilhouetten am Rand (x, y, Drehung, Skalierung).
        for s in [[-8, 90, -35, 3.1], [228, 60, 40, 3.4], [-14, 230, -70, 2.6], [232, 200, 75, 2.8], [150, -6, 170, 2.2]] {
            var l = c
            l.translateBy(x: s[0], y: s[1]); l.rotate(by: .degrees(s[2])); l.scaleBy(x: s[3], y: s[3])
            l.fill(leaf, with: .color(look.tint(1)))
        }

        // Zweige als Umriss (halb deckend): Stiel mit drei Blättchen.
        for s in [[40, 150, -12, 0.8], [184, 132, 14, 0.7], [26, 58, 20, 0.55], [196, 34, -18, 0.55]] {
            var l = c
            l.translateBy(x: s[0], y: s[1]); l.rotate(by: .degrees(s[2])); l.scaleBy(x: s[3], y: s[3])
            var p = Path()
            p.move(to: .zero); p.addQuadCurve(to: CGPoint(x: 0, y: -50), control: CGPoint(x: 2, y: -24))
            for (i, y) in [-14.0, -28, -42].enumerated() {
                let d: CGFloat = i % 2 == 0 ? -1 : 1
                p.move(to: CGPoint(x: 0, y: y))
                p.addQuadCurve(to: CGPoint(x: d * 12, y: y - 10), control: CGPoint(x: d * 9, y: y - 2))
                p.addQuadCurve(to: CGPoint(x: 0, y: y), control: CGPoint(x: d * 3, y: y - 10))
            }
            l.stroke(p, with: .color(look.ink.opacity(0.5)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
        }

        // Punkte.
        let dots: [[CGFloat]] = [[64, 58], [160, 64], [110, 34], [36, 108], [186, 92], [78, 150], [142, 142], [20, 30], [204, 120]]
        for (i, d) in dots.enumerated() {
            let r: CGFloat = i % 3 == 0 ? 2.6 : 1.7
            c.fill(Path(ellipseIn: CGRect(x: d[0] - r, y: d[1] - r, width: 2 * r, height: 2 * r)), with: .color(look.ink.opacity(0.3)))
        }

        // Symbole: wenige ruhige Lichtpunkte (gut, keine Kreuze) oder Tropfen (Hinweis, handeln); bei „unbekannt“ keine.
        for (i, s) in ([[52, 82, 1], [170, 46, 0.8], [30, 130, 0.7], [188, 164, 1], [116, 70, 0.6], [96, 20, 0.7]] as [[CGFloat]]).enumerated() {
            let (x, y, k) = (s[0], s[1], s[2])
            var p = Path()
            switch look.deco {
            case .spark:
                guard i % 2 == 0 else { continue }      // nur drei Lichtpunkte (Index 0, 2, 4)
                let r = 2.4 * k
                let glow = t == nil ? 1 : 0.7 + 0.3 * wave(t, 7 + CGFloat(i) * 1.3, CGFloat(i) * 1.9)   // langsam, ruhig
                c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(look.ink.opacity(0.28 * glow)))
                continue
            case .drop:
                p.move(to: CGPoint(x: x, y: y - 6 * k))
                p.addQuadCurve(to: CGPoint(x: x, y: y + 5 * k), control: CGPoint(x: x + 5 * k, y: y + k))
                p.addQuadCurve(to: CGPoint(x: x, y: y - 6 * k), control: CGPoint(x: x - 5 * k, y: y + k))
            case .none: continue
            }
            // Funkeln: Deckkraft schwankt je Symbol mit eigenem Takt zwischen 45 % und 100 % (nur mit Zeit).
            let glint = t == nil ? 1 : 0.45 + 0.55 * pow((wave(t, 3.2 + CGFloat(i) * 0.8, CGFloat(i) * 1.9) + 1) / 2, 2)
            c.stroke(p, with: .color(look.ink.opacity(0.5 * glint)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
    }

    // MARK: Pflanze und Topf

    private static func drawPlant(_ ctx: GraphicsContext, _ size: CGSize, _ look: Look, reserve: CGFloat, _ t: CGFloat?, _ kick: Kick) {
        // Raum der Skizze: x −115…115, y −215…25 (Ursprung = Topfmitte); Unterkante sitzt über dem Kärtchen, Skala „meet“.
        let s = max(0.1, min(size.width * 0.92 / 230, (size.height * 0.9 - reserve) / 240))
        var c = ctx
        c.translateBy(x: size.width / 2, y: size.height - reserve - 25 * s)
        c.scaleBy(x: s, y: s)

        let drop = look.drop
        // Atmen: Stängel und Blätter wachsen/schrumpfen um ±1,5 % um den Stängelfuß, der Topf bleibt ruhig.
        var b = c
        let breath = 1 + 0.015 * wave(t, 6.5)
        // Böe: schiebt alles leicht nach rechts, verstärkt Ausschlag (Stängel ×2,2, Blätter ×2,5) und lässt kurz zittern.
        let g = gust(t)
        let ripple = wave(t, 1.1, 0.6)
        b.translateBy(x: 0, y: -48); b.scaleBy(x: breath, y: breath); b.translateBy(x: 0, y: 48)
        let ends: [(CGFloat, CGFloat)] = [(-64, -110), (64, -106), (-36, -150), (38, -146), (0, -168)]
        for (si, (ex, ey)) in ends.enumerated() {
            let sw = (0.75 * wave(t, 5.4 + CGFloat(si) * 0.7, CGFloat(si) * 1.3) + 0.45 * wave(t, 3.1 + CGFloat(si) * 0.45, CGFloat(si) * 2.3))
                * (1 + 1.2 * g) + 1.5 * kick.osc(CGFloat(si) * 0.8)      // je Stängel eigene Phase, zwei ungleiche Takte; Tipp (E2) addiert
            let p0 = CGPoint(x: ex * 0.12, y: -48), p1 = CGPoint(x: ex * 0.45 + 0.9 * sw + 2.5 * g, y: -100)
            let p2 = CGPoint(x: ex + 2.4 * sw + 6 * g + 0.8 * g * ripple, y: ey + drop * (abs(ex) / 60 + 0.3))
            func q(_ t: CGFloat) -> CGPoint {
                let a = (1 - t) * (1 - t), b = 2 * (1 - t) * t, d = t * t
                return CGPoint(x: a * p0.x + b * p1.x + d * p2.x, y: a * p0.y + b * p1.y + d * p2.y)
            }
            var stem = Path(); stem.move(to: p0); stem.addQuadCurve(to: p2, control: p1)
            b.stroke(stem, with: .color(look.line), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            let lean: CGFloat = ex == 0 ? 0 : (ex > 0 ? 1 : -1)
            for (i, s) in [0.3, 0.5, 0.7, 0.88].enumerated() {
                let side: CGFloat = i % 2 == 1 ? 1 : -1
                // Spitzen wiegen mehr als der Fuß: Ausschlag 0,9° (unten) bis 3° (oben), eigene Phase je Blatt.
                let amp = (1.2 + 1.5 * CGFloat(i)) * (1 + 1.5 * g)
                let flutter = amp * (0.7 * wave(t, 4.6 + CGFloat(si) * 0.5 + CGFloat(i) * 0.3, CGFloat(si) * 1.3 + CGFloat(i) * 0.8)
                                     + 0.3 * wave(t, 2.3 + CGFloat(si) * 0.37 + CGFloat(i) * 0.21, CGFloat(si) * 0.7 + CGFloat(i) * 1.9))
                let rot = side * (62 - CGFloat(i) * 9 + drop * 0.8) + lean * 6 + flutter + g * (4 + 3 * ripple) + (2 + 1.5 * CGFloat(i)) * kick.osc(CGFloat(si) * 0.8 + CGFloat(i) * 0.5 + 0.4)
                drawLeaf(b, at: q(s), rot: rot, scale: 1.12 - CGFloat(i) * 0.1 - (si > 1 ? 0.06 : 0), look.leaves[(i + si) % 3], look.line)
            }
            drawLeaf(b, at: p2, rot: lean * (16 + drop * 0.9) + (4.6 + 6 * g) * wave(t, 4.1 + CGFloat(si) * 0.5, CGFloat(si) * 2.1) + g * (5 + 3 * ripple) + 7 * kick.osc(CGFloat(si) * 0.8 + 1.2), scale: 0.95, look.leaves[si % 3], look.line)
        }
        // Alle 7 s löst sich (bei Hinweis/Handeln) ein Tropfen von einer Blattspitze rechts und fällt neben dem Topf zu Boden.
        if look.deco == .drop, let t {
            let u = t.truncatingRemainder(dividingBy: 7) / 2.2
            if u < 1 {
                let y = -62 + 76 * u * u
                var d = Path()
                d.move(to: CGPoint(x: 0, y: -7)); d.addQuadCurve(to: CGPoint(x: 0, y: 6), control: CGPoint(x: 6.5, y: 0))
                d.addQuadCurve(to: CGPoint(x: 0, y: -7), control: CGPoint(x: -6.5, y: 0))
                var dc = c; dc.translateBy(x: 96, y: y)
                dc.fill(d, with: .color(Color(red: 0.30, green: 0.62, blue: 0.85).opacity(min(1, u * 8) * (u < 0.9 ? 1 : (1 - u) * 10))))
            }
        }
        drawPot(c, look)
    }

    /// Blatt in der Form des Herbs-Logos (`herbsLeafPath`): linke Hälfte heller, helle Mittelrippe, dunkle Kontur.
    private static let leaf: Path = {
        var p = Path()
        herbsLeafPath(&p, rect: CGRect(x: -16, y: -44, width: 32, height: 44), base: CGPoint(x: 0.5, y: 1), tip: CGPoint(x: 0.5, y: 0), width: 0.5)
        return p
    }()

    private static func drawLeaf(_ ctx: GraphicsContext, at p: CGPoint, rot: CGFloat, scale: CGFloat, _ col: (Color, Color), _ line: Color) {
        var c = ctx
        c.translateBy(x: p.x, y: p.y); c.rotate(by: .degrees(rot)); c.scaleBy(x: scale, y: scale)
        c.fill(leaf, with: .color(col.0))
        c.drawLayer { l in
            l.clip(to: Path(CGRect(x: -20, y: -48, width: 20, height: 50)))
            l.fill(leaf, with: .color(col.1))
        }
        c.stroke(leaf, with: .color(line), style: StrokeStyle(lineWidth: 1.5 / scale, lineCap: .round, lineJoin: .round))
        var rib = Path(); rib.move(to: CGPoint(x: 0, y: -3)); rib.addLine(to: CGPoint(x: 0, y: -36))
        c.stroke(rib, with: .color(col.1), style: StrokeStyle(lineWidth: 1.7 / scale, lineCap: .round))
    }

    /// Terrakotta-Topf mit mintfarbenem Band, Rand mit Glanzlinie, Untersetzer und Bodenschatten.
    private static func drawPot(_ c: GraphicsContext, _ look: Look) {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        func draw(_ p: Path, fill: Color, width: CGFloat = 2) {
            c.fill(p, with: .color(fill))
            c.stroke(p, with: .color(look.line), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        c.fill(Path(ellipseIn: CGRect(x: -50, y: 7, width: 100, height: 14)), with: .color(look.line.opacity(0.22)))
        var saucer = Path()
        saucer.move(to: pt(-30, 8)); saucer.addLine(to: pt(-30, 14)); saucer.addQuadCurve(to: pt(30, 14), control: pt(0, 20))
        saucer.addLine(to: pt(30, 8)); saucer.closeSubpath()
        draw(saucer, fill: look.potLight)
        var body = Path()
        body.move(to: pt(-42, -42)); body.addQuadCurve(to: pt(-31, 10), control: pt(-48, -8))
        body.addQuadCurve(to: pt(31, 10), control: pt(0, 17)); body.addQuadCurve(to: pt(42, -42), control: pt(48, -8)); body.closeSubpath()
        draw(body, fill: look.pot)
        var band = Path()
        band.move(to: pt(-45, -26)); band.addQuadCurve(to: pt(45, -26), control: pt(0, -20)); band.addLine(to: pt(44, -14))
        band.addQuadCurve(to: pt(-44, -14), control: pt(0, -8)); band.closeSubpath()
        draw(band, fill: look.band, width: 1.6)
        var shine = Path(); shine.move(to: pt(-30, -6)); shine.addQuadCurve(to: pt(-22, 7), control: pt(-28, 2))
        c.stroke(shine, with: .color(look.potLight), style: StrokeStyle(lineWidth: 4, lineCap: .round))
        draw(Path(roundedRect: CGRect(x: -46, y: -56, width: 92, height: 17), cornerRadius: 7), fill: look.pot)
        var rim = Path(); rim.move(to: pt(-38, -50)); rim.addLine(to: pt(38, -50))
        c.stroke(rim, with: .color(look.potLight), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
    }

    // MARK: Farben je Zustand

    enum Deco { case spark, drop, none }

    /// Alle Farben einer Stimmung (hell/dunkel), Werte aus der Skizze. Dekor ohne Text darauf.
    struct Look {
        let sky: [Color]
        let deco: Deco
        let drop: CGFloat
        let leaves: [(Color, Color)]
        let ink: Color, line: Color, pot: Color, potLight: Color, band: Color, shine: Color
        private let rgb: (Double, Double, Double), alphas: [Double]

        func tint(_ i: Int) -> Color { Color(red: rgb.0 / 255, green: rgb.1 / 255, blue: rgb.2 / 255).opacity(alphas[i]) }

        init(_ mood: HomeLevel, dark: Bool) {
            func c(_ hex: UInt32) -> Color { Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
            let fresh = [(c(0x4CAF60), c(0x7CCB84)), (c(0x2E8A4A), c(0x5BB36A)), (c(0x3E9A55), c(0x6DC27A))]
            let top: UInt32
            switch mood {
            case .good: (top, deco, drop, leaves, rgb) = (dark ? 0x1E5C40 : 0xCFE8D5, .spark, 0, fresh, dark ? (102, 187, 106) : (30, 127, 82))
            case .notice: (top, deco, drop, leaves, rgb) = (dark ? 0x3B4A26 : 0xF3E6BE, .drop, 14, fresh, dark ? (240, 190, 80) : (180, 140, 40))
            case .action:
                (top, deco, drop, rgb) = (dark ? 0x5A2E24 : 0xF3CDB8, .drop, 34, dark ? (255, 140, 110) : (170, 70, 40))
                leaves = [(c(0xC2AB4E), c(0xE0CC7A)), (c(0xA68E3E), c(0xCDB765)), (c(0xB79F46), c(0xD8C470))]
            case .unknown:
                (top, deco, drop, rgb) = (dark ? 0x2A3A33 : 0xE3E6E0, .none, 10, dark ? (180, 195, 185) : (90, 100, 95))
                leaves = [(c(0x9AA89F), c(0xB9C5BD)), (c(0x8B9990), c(0xAAB8B0)), (c(0x93A198), c(0xB2C0B8))]
            }
            sky = [c(top), HerbsColors.paper]
            alphas = dark ? [0.07, 0.1, 0.14] : [0.1, 0.14, 0.2]
            shine = dark ? Color.white.opacity(0.05) : Color.white.opacity(0.4)
            ink = c(dark ? 0xEAF2EC : 0x14301F)
            line = c(dark ? 0x08170F : 0x14301F)
            pot = c(dark ? 0xB8683F : 0xC9805A); potLight = c(dark ? 0xD58A5E : 0xE3A683); band = c(dark ? 0x5FA88A : 0xCDE9DA)
        }
    }
}

#Preview {
    VStack(spacing: 0) {
        ForEach([HomeLevel.good, .notice, .action, .unknown], id: \.self) { PlantHero(mood: $0, bottomReserve: 10) }
    }
}
