import SwiftUI

/// Die Zeichnung der Start-Bühne ohne Zeitgeber und Gesten: Himmel, Hügel, Pflanze, Topf und ihre Farben je Zustand.
/// `PlantHero` bewegt sie auf der Startseite, das Widget (C83) zeigt sie als Standbild. Ohne Zeit (`t == nil`) steht alles still.
enum PlantDrawing {
    /// Haltung der Pflanze während eines Wechsels. `delay` = Platz des Blatts in der Welle (s).
    struct Pose {
        let from: Look, to: Look
        let age: CGFloat
        let springs: Bool, motes: Bool

        /// Standbild ohne Wechsel (Widget).
        static func still(_ look: Look) -> Pose { Pose(from: look, to: look, age: .infinity, springs: false, motes: false) }

        static func ease(_ x: CGFloat) -> CGFloat { let u = min(1, max(0, x)); return u * u * (3 - 2 * u) }

        /// Aufrichten federt (Überschwingen rund 11 %), Hängenlassen sinkt weich.
        private func progress(_ delay: CGFloat) -> CGFloat {
            let a = age - delay
            guard a > 0 else { return 0 }
            guard springs else { return Self.ease(a / 1.2) }
            guard a < 2 else { return 1 }
            return 1 - exp(-5.5 * a) * (cos(8 * a) + 0.69 * sin(8 * a))
        }

        func drop(_ delay: CGFloat) -> CGFloat { from.drop + (to.drop - from.drop) * progress(delay) }

        func leaf(_ i: Int, _ delay: CGFloat) -> (Color, Color) {
            let p = Self.ease((age - delay) / 0.5), a = from.leaves[i], b = to.leaves[i]
            return (a.0.mixed(b.0, p).color, a.1.mixed(b.1, p).color)
        }
    }

    /// Maße der Szene: wo der Topf steht und wie groß die Pflanze ist (ein Maß für Himmel, Hügel und Pflanze).
    struct Ground {
        let size: CGSize
        /// Maßstab der Pflanze (Raum 230 × 240, Ursprung = Topfmitte).
        let scale: CGFloat
        /// Bildschirmhöhe der Topfmitte.
        let y: CGFloat

        init(size: CGSize, topInset: CGFloat) {
            self.size = size
            scale = max(0.1, min(size.width * 0.97 / 230, (size.height - topInset - 8) / 240, 3))
            y = size.height - 6 - 22 * scale
        }
    }

    /// Sanfte Böe 0…1 (E1): je 8-s-Fenster eine Böe von 3 s Dauer mit gesetztem, aber unregelmäßigem Start
    /// (Abstand 5,5-10,5 s). Rein aus `t` berechnet, kein zweiter Zeitgeber; ohne Zeit (Standbild) 0.
    static func gust(_ t: CGFloat?) -> CGFloat {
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
    struct Kick {
        static let cap: CGFloat = 1.6
        static let none = Kick(strength: 0, age: 0)
        let strength: CGFloat
        let age: CGFloat
        var env: CGFloat { age < 0 || age > 1.5 ? 0 : strength * pow(1 - age / 1.5, 2) }
        func osc(_ phase: CGFloat) -> CGFloat { env == 0 ? 0 : env * sin(2 * .pi * age / 0.6 - phase) }
    }

    /// Sinus mit Periode (s) und Phase; ohne Zeit (Standbild) 0.
    static func wave(_ t: CGFloat?, _ period: CGFloat, _ phase: CGFloat = 0) -> CGFloat {
        guard let t else { return 0 }
        return sin(2 * .pi * t / period + phase)
    }

    // MARK: Himmel und Hügel

    static func drawScene(_ ctx: GraphicsContext, _ g: Ground, _ look: Look, _ t: CGFloat?, _ paperColor: Color) {
        let (w, h, s) = (g.size.width, g.size.height, g.scale)
        ctx.fill(Path(CGRect(origin: .zero, size: g.size)),
                 with: .linearGradient(Gradient(colors: [look.top.color, look.low.color]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))

        // Lichthof hinter der Krone; atmet kaum merklich.
        let center = CGPoint(x: w / 2, y: g.y - 128 * s), glow = 1 + 0.018 * wave(t, 6.5)
        for (r, a) in [(108.0, look.halo * 0.6), (80.0, look.halo)] {
            let r = r * s * glow
            ctx.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(a)))
        }

        // Zwei Hügelketten. Sie driften sehr langsam gegeneinander.
        func hill(_ y: CGFloat, _ amp: CGFloat, _ phase: CGFloat) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: 0, y: h))
            for i in 0...24 {
                let u = CGFloat(i) / 24
                p.addLine(to: CGPoint(x: u * w, y: y + amp * (sin(u * 2 * .pi + phase) + 0.4 * sin(u * 4 * .pi + phase * 1.6))))
            }
            p.addLine(to: CGPoint(x: w, y: h)); p.closeSubpath()
            return p
        }
        ctx.fill(hill(g.y - 72 * s, 12 * s, 0.6 + 0.22 * wave(t, 29)), with: .color(look.back.color))
        ctx.fill(hill(g.y - 32 * s, 9 * s, 3.4 + 0.18 * wave(t, 23, 1.2)), with: .color(look.front.color))

        // Vorn der Hügel in Papierfarbe: Er trägt den Topf und geht unten ohne Kante in die Aussage über.
        var paper = Path()
        let crest = g.y - 16 * s
        paper.move(to: CGPoint(x: 0, y: h + 1)); paper.addLine(to: CGPoint(x: 0, y: h - 4))
        paper.addCurve(to: CGPoint(x: w / 2, y: crest), control1: CGPoint(x: w * 0.17, y: h - 4 - (h - crest) * 0.6), control2: CGPoint(x: w * 0.33, y: crest))
        paper.addCurve(to: CGPoint(x: w, y: h - 4), control1: CGPoint(x: w * 0.67, y: crest), control2: CGPoint(x: w * 0.83, y: h - 4 - (h - crest) * 0.6))
        paper.addLine(to: CGPoint(x: w, y: h + 1)); paper.closeSubpath()
        ctx.fill(paper, with: .color(paperColor))
    }

    /// Lichtpunkte, die einmal aus der Krone steigen, wenn sich die Pflanze erholt.
    static func drawMotes(_ ctx: GraphicsContext, _ g: Ground, _ look: Look, _ pose: Pose) {
        guard pose.motes, pose.age < 2.6 else { return }
        for i in 0..<14 {
            let f = CGFloat(i), u = (pose.age - 0.25 - f * 0.05) / 1.5
            guard u > 0, u < 1 else { continue }
            let x = (f * 47).truncatingRemainder(dividingBy: 170) - 85 + 6 * sin(u * 5 + f)
            let y = -70 - (f * 31).truncatingRemainder(dividingBy: 70) - 75 * Pose.ease(u)
            let r = (1.4 + (f * 7).truncatingRemainder(dividingBy: 3) * 0.7) * g.scale
            ctx.fill(Path(ellipseIn: CGRect(x: g.size.width / 2 + x * g.scale - r, y: g.y + y * g.scale - r, width: 2 * r, height: 2 * r)),
                     with: .color(look.mote.color.opacity(0.9 * sin(.pi * u))))
        }
    }

    // MARK: Pflanze und Topf

    static func drawPlant(_ ctx: GraphicsContext, _ ground: Ground, _ look: Look, _ pose: Pose, _ t: CGFloat?, _ kick: Kick) {
        var c = ctx
        c.translateBy(x: ground.size.width / 2, y: ground.y)
        c.scaleBy(x: ground.scale, y: ground.scale)

        // Atmen: Stängel und Blätter wachsen/schrumpfen um ±1,5 % um den Stängelfuß, der Topf bleibt ruhig.
        var b = c
        let breath = 1 + 0.015 * wave(t, 6.5)
        // Böe: schiebt alles leicht nach rechts, verstärkt Ausschlag (Stängel ×2,2, Blätter ×2,5) und lässt kurz zittern.
        let g = gust(t)
        let ripple = wave(t, 1.1, 0.6)
        b.translateBy(x: 0, y: -48); b.scaleBy(x: breath, y: breath); b.translateBy(x: 0, y: 48)
        let ends: [(CGFloat, CGFloat)] = [(-64, -110), (64, -106), (-36, -150), (38, -146), (0, -168)]
        for (si, (ex, ey)) in ends.enumerated() {
            let late = CGFloat(si) * 0.07      // Platz des Stängels in der Welle
            let drop = pose.drop(late + 0.2)
            let sw = (0.75 * wave(t, 5.4 + CGFloat(si) * 0.7, CGFloat(si) * 1.3) + 0.45 * wave(t, 3.1 + CGFloat(si) * 0.45, CGFloat(si) * 2.3))
                * (1 + 1.2 * g) + 1.5 * kick.osc(CGFloat(si) * 0.8)      // je Stängel eigene Phase, zwei ungleiche Takte; Tipp (E2) addiert
            let p0 = CGPoint(x: ex * 0.12, y: -48), p1 = CGPoint(x: ex * 0.45 + 0.9 * sw + 2.5 * g, y: -100)
            let p2 = CGPoint(x: ex + 2.4 * sw + 6 * g + 0.8 * g * ripple, y: ey + drop * (abs(ex) / 60 + 0.3))
            func q(_ t: CGFloat) -> CGPoint {
                let a = (1 - t) * (1 - t), b = 2 * (1 - t) * t, d = t * t
                return CGPoint(x: a * p0.x + b * p1.x + d * p2.x, y: a * p0.y + b * p1.y + d * p2.y)
            }
            var stem = Path(); stem.move(to: p0); stem.addQuadCurve(to: p2, control: p1)
            b.stroke(stem, with: .color(look.line.color), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            let lean: CGFloat = ex == 0 ? 0 : (ex > 0 ? 1 : -1)
            for (i, s) in [0.3, 0.5, 0.7, 0.88].enumerated() {
                let side: CGFloat = i % 2 == 1 ? 1 : -1
                let wait = late + CGFloat(i) * 0.07, leafDrop = pose.drop(wait)      // von unten nach oben
                // Spitzen wiegen mehr als der Fuß: Ausschlag 0,9° (unten) bis 3° (oben), eigene Phase je Blatt.
                let amp = (1.2 + 1.5 * CGFloat(i)) * (1 + 1.5 * g)
                let flutter = amp * (0.7 * wave(t, 4.6 + CGFloat(si) * 0.5 + CGFloat(i) * 0.3, CGFloat(si) * 1.3 + CGFloat(i) * 0.8)
                                     + 0.3 * wave(t, 2.3 + CGFloat(si) * 0.37 + CGFloat(i) * 0.21, CGFloat(si) * 0.7 + CGFloat(i) * 1.9))
                let rot = side * (62 - CGFloat(i) * 9 + leafDrop * 0.8) + lean * 6 + flutter + g * (4 + 3 * ripple) + (2 + 1.5 * CGFloat(i)) * kick.osc(CGFloat(si) * 0.8 + CGFloat(i) * 0.5 + 0.4)
                drawLeaf(b, at: q(s), rot: rot, scale: 1.12 - CGFloat(i) * 0.1 - (si > 1 ? 0.06 : 0), pose.leaf((i + si) % 3, wait), look)
            }
            drawLeaf(b, at: p2, rot: lean * (16 + drop * 0.9) + (4.6 + 6 * g) * wave(t, 4.1 + CGFloat(si) * 0.5, CGFloat(si) * 2.1) + g * (5 + 3 * ripple) + 7 * kick.osc(CGFloat(si) * 0.8 + 1.2), scale: 0.95, pose.leaf(si % 3, late + 0.28), look)
        }
        // Alle 7 s löst sich (bei Hinweis/Handeln) ein Tropfen von einer Blattspitze rechts und fällt neben dem Topf zu Boden.
        if look.drips, let t {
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
    static let leaf: Path = {
        var p = Path()
        herbsLeafPath(&p, rect: CGRect(x: -16, y: -44, width: 32, height: 44), base: CGPoint(x: 0.5, y: 1), tip: CGPoint(x: 0.5, y: 0), width: 0.5)
        return p
    }()

    static func erase(_ ctx: GraphicsContext, _ path: Path) {
        var c = ctx
        c.blendMode = .destinationOut
        c.fill(path, with: .color(.black))
    }

    static func drawLeaf(_ ctx: GraphicsContext, at p: CGPoint, rot: CGFloat, scale: CGFloat, _ col: (Color, Color), _ look: Look) {
        var c = ctx
        c.translateBy(x: p.x, y: p.y); c.rotate(by: .degrees(rot)); c.scaleBy(x: scale, y: scale)
        if look.mono { erase(c, leaf) }
        c.fill(leaf, with: .color(col.0))
        c.drawLayer { l in
            l.clip(to: Path(CGRect(x: -20, y: -48, width: 20, height: 50)))
            l.fill(leaf, with: .color(col.1))
        }
        c.stroke(leaf, with: .color(look.line.color), style: StrokeStyle(lineWidth: 1.5 / scale, lineCap: .round, lineJoin: .round))
        var rib = Path(); rib.move(to: CGPoint(x: 0, y: -3)); rib.addLine(to: CGPoint(x: 0, y: -36))
        c.stroke(rib, with: .color(col.1), style: StrokeStyle(lineWidth: 1.7 / scale, lineCap: .round))
    }

    /// Terrakotta-Topf mit mintfarbenem Band, Rand mit Glanzlinie, Untersetzer und Bodenschatten.
    static func drawPot(_ c: GraphicsContext, _ look: Look) {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        func draw(_ p: Path, fill: Color, width: CGFloat = 2) {
            if look.mono { erase(c, p) }
            c.fill(p, with: .color(fill))
            c.stroke(p, with: .color(look.line.color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        c.fill(Path(ellipseIn: CGRect(x: -52, y: 7, width: 104, height: 14)), with: .color(look.line.color.opacity(0.2)))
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

    /// Farbe als Zahlen: `mixed` rechnet je Bild nur drei Zahlen. `Color.mix` mischt in einem anderen Farbraum, die Zwischentöne wären andere.
    struct Tone {
        let r, g, b: Double
        /// Nur für die einfarbige Fassung unter 1: Dort tragen Helligkeitsstufen von Weiß die Zeichnung.
        private(set) var alpha = 1.0
        init(_ hex: UInt32) { (r, g, b) = (Double(hex >> 16 & 255) / 255, Double(hex >> 8 & 255) / 255, Double(hex & 255) / 255) }
        init(white alpha: Double) { (r, g, b) = (1, 1, 1); self.alpha = alpha }
        private init(r: Double, g: Double, b: Double) { (self.r, self.g, self.b) = (r, g, b) }
        var color: Color { Color(red: r, green: g, blue: b).opacity(alpha) }
        func mixed(_ o: Tone, _ p: CGFloat) -> Tone {
            if alpha != 1 || o.alpha != 1 { return o }      // einfarbig: nur Standbild
            let p = Double(p)
            return Tone(r: r + (o.r - r) * p, g: g + (o.g - g) * p, b: b + (o.b - b) * p)
        }
    }

    /// Alle Farben einer Stimmung (hell/dunkel), Werte aus der Skizze. Dekor ohne Text darauf.
    struct Look {
        /// Himmel oben und unten, hintere und vordere Hügelkette.
        private(set) var top: Tone, low: Tone, back: Tone, front: Tone
        /// Deckkraft des Lichthofs.
        let halo: Double
        /// Bei Hinweis und „jetzt handeln“ fällt ab und zu ein Tropfen.
        let drips: Bool
        /// Wie weit die Blätter hängen (Grad-Maß der Skizze).
        let drop: CGFloat
        let leaves: [(Tone, Tone)]
        let line: Tone, mote: Tone
        let pot: Color, potLight: Color, band: Color
        /// Einfarbig (Widget, getönt und durchsichtig): iOS behält dort nur die Deckkraft. Jede Fläche löscht zuerst, was unter ihr liegt,
        /// sonst addierten sich die durchscheinenden Blätter zu einem Fleck.
        let mono: Bool

        /// So tief hängt die Pflanze vor dem Aufrichten, deutlich tiefer als bei „handeln“ (34).
        static let hang: CGFloat = 56

        init(_ mood: HomeLevel, dark: Bool, drop hanging: CGFloat? = nil, mono: Bool = false) {
            self.mono = mono
            let sag: CGFloat, scene: [UInt32], leaf: [(UInt32, UInt32)]
            let fresh: [(UInt32, UInt32)] = [(0x4CAF60, 0x7CCB84), (0x2E8A4A, 0x5BB36A), (0x3E9A55, 0x6DC27A)]
            switch mood {
            case .good, .settling:
                (drips, sag, leaf) = (false, 0, fresh)
                scene = dark ? [0x245640, 0x183A2A, 0x1D4633, 0x265843] : [0xCFE5D0, 0xF3F5E6, 0xC6DEC8, 0xA3CAA9]
            case .notice:
                (drips, sag, leaf) = (true, 22, fresh)
                scene = dark ? [0x4A4420, 0x2F3D24, 0x3D4727, 0x36492A] : [0xF0D99A, 0xF8ECC8, 0xEFDBA8, 0xE2C88A]
            case .action:
                (drips, sag) = (true, 34)
                leaf = [(0xC2AB4E, 0xE0CC7A), (0xA68E3E, 0xCDB765), (0xB79F46, 0xD8C470)]
                scene = dark ? [0x5A2E24, 0x3B2C22, 0x55332A, 0x4A3527] : [0xF0BFA6, 0xF8E2D2, 0xEDC4AE, 0xE0A98D]
            case .unknown:
                (drips, sag) = (false, 10)
                leaf = [(0x9AA89F, 0xB9C5BD), (0x8B9990, 0xAAB8B0), (0x93A198, 0xB2C0B8)]
                scene = dark ? [0x2A3A33, 0x1D3028, 0x2B3C34, 0x30443B] : [0xDFE3DC, 0xEEF0EA, 0xD5DAD2, 0xC2CABF]
            }
            drop = hanging ?? sag
            (top, low, back, front) = (Tone(scene[0]), Tone(scene[1]), Tone(scene[2]), Tone(scene[3]))
            let dim = mood == .unknown ? 0.5 : 1      // veraltet oder unbekannt: blasser
            leaves = mono ? [(0.36, 0.6), (0.24, 0.46), (0.3, 0.53)].map { (Tone(white: $0.0 * dim), Tone(white: $0.1 * dim)) }
                : leaf.map { (Tone($0.0), Tone($0.1)) }
            halo = dark ? 0.06 : 0.4
            line = mono ? Tone(white: 1) : Tone(dark ? 0x08170F : 0x14301F)
            mote = Tone(dark ? 0xFFE9A8 : 0xFFFFFF)
            func c(_ hex: UInt32) -> Color { Tone(hex).color }
            if mono {
                (pot, potLight, band) = (.white.opacity(0.22), .white.opacity(0.6), .white.opacity(0.5))
                return
            }
            pot = c(dark ? 0xB8683F : 0xC9805A); potLight = c(dark ? 0xD58A5E : 0xE3A683); band = c(dark ? 0x5FA88A : 0xCDE9DA)
        }

        /// Himmel und Hügel auf dem Weg zu `o`; Blätter und Neigung mischt `Pose` einzeln.
        func mixed(_ o: Look, _ p: CGFloat) -> Look {
            var m = o
            (m.top, m.low, m.back, m.front) = (top.mixed(o.top, p), low.mixed(o.low, p), back.mixed(o.back, p), front.mixed(o.front, p))
            return m
        }
    }
}
