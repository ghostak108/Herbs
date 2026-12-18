// Erzeugt die App-Icons (1024 px) für Herbs: zwei Blätter (Linienlogo wie HerbsLogo) auf grünem Verlauf.
// Aufruf: swift make-icon.swift <Ausgabeordner>
// Erzeugt AppIcon-light.png (Standard), AppIcon-dark.png, AppIcon-tinted.png (Graustufen, transparent).
import AppKit
import CoreGraphics

let size = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."

/// Blatt von `base` nach `tip` (Einheitskoordinaten, y nach unten wie in SwiftUI) mit Mittelrippe; spiegelt `HerbsLogoShape`.
func addLeaf(_ p: CGMutablePath, _ map: (CGFloat, CGFloat) -> CGPoint, base: CGPoint, tip: CGPoint, width: CGFloat) {
    let d = CGPoint(x: tip.x - base.x, y: tip.y - base.y)
    let n = CGPoint(x: -d.y * width, y: d.x * width)
    func at(_ t: CGFloat, _ s: CGFloat) -> CGPoint { map(base.x + d.x * t + n.x * s, base.y + d.y * t + n.y * s) }
    p.move(to: map(base.x, base.y))
    p.addCurve(to: map(tip.x, tip.y), control1: at(0.2, 1), control2: at(0.75, 0.8))
    p.addCurve(to: map(base.x, base.y), control1: at(0.75, -0.8), control2: at(0.2, -1))
    p.closeSubpath()
    p.move(to: at(0.12, 0)); p.addLine(to: at(0.7, 0))
}

func render(_ name: String, background: [CGColor]?, glyph: CGColor) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = CGFloat(size)
    if let bg = background {
        let g = CGGradient(colorsSpace: cs, colors: bg as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: s), end: CGPoint(x: 0, y: 0), options: [])
    }
    // Logo-Quadrat 600 px, mittig; Einheitskoordinaten (y nach unten) -> CoreGraphics (y nach oben)
    let box: CGFloat = 600, ox = (s - box * 0.9) / 2, oy = (s - box) / 2
    let map: (CGFloat, CGFloat) -> CGPoint = { x, y in CGPoint(x: ox + x * box * 0.9, y: oy + (1 - y) * box) }
    let p = CGMutablePath()
    addLeaf(p, map, base: CGPoint(x: 0.5, y: 0.62), tip: CGPoint(x: 0.88, y: 0.02), width: 0.34)
    addLeaf(p, map, base: CGPoint(x: 0.42, y: 0.78), tip: CGPoint(x: 0.1, y: 0.4), width: 0.42)
    p.move(to: map(0.5, 0.62)); p.addLine(to: map(0.5, 1.0))
    ctx.setStrokeColor(glyph); ctx.setLineWidth(40); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.addPath(p); ctx.strokePath()

    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
}

// Farben = Herbs-Palette (HerbsGreen / HerbsGreenDeep / HerbsCream), hell und dunkel.
let cream = CGColor(red: 0xF6 / 255, green: 0xF1 / 255, blue: 0xD6 / 255, alpha: 1)
render("AppIcon-light",
       background: [CGColor(red: 0x1E / 255, green: 0x7F / 255, blue: 0x52 / 255, alpha: 1),
                    CGColor(red: 0x14 / 255, green: 0x57 / 255, blue: 0x3A / 255, alpha: 1)],
       glyph: cream)
render("AppIcon-dark",
       background: [CGColor(red: 0x14 / 255, green: 0x3D / 255, blue: 0x2B / 255, alpha: 1),
                    CGColor(red: 0x0E / 255, green: 0x2A / 255, blue: 0x1F / 255, alpha: 1)],
       glyph: CGColor(red: 0xF2 / 255, green: 0xED / 255, blue: 0xCF / 255, alpha: 1))
render("AppIcon-tinted", background: nil, glyph: CGColor(gray: 1, alpha: 1))
