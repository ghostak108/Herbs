// Erzeugt das App-Icon als Icon-Composer-Datei (C51): Logo wie `HerbsLogoShape`, Markengrün #183A2A, Sand #FFFBF2. Glanz und Tönung rechnet das System.
// Aufruf: swift Frontend/Tools/make-icon.swift Frontend/HydroApp/HydroApp/AppIcon   (schreibt AppIcon.icon)
// Ansehen: im Icon Composer öffnen (Xcode → Open Developer Tool).
import Foundation
import CoreGraphics
// Logo wie HerbsLogoShape, als gefüllte Umrisse für Icon Composer (1024er Fläche, y nach unten)
let box: CGFloat = 640, ox = (1024 - box * 0.9) / 2, oy = (1024 - box) / 2
func m(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * box * 0.9, y: oy + y * box) }
func leaf(_ b: CGPoint, _ t: CGPoint, _ w: CGFloat) -> (outline: CGPath, rib: CGPath) {
  let d = CGPoint(x: t.x - b.x, y: t.y - b.y), n = CGPoint(x: -d.y * w, y: d.x * w)
  func at(_ q: CGFloat, _ s: CGFloat) -> CGPoint { m(b.x + d.x * q + n.x * s, b.y + d.y * q + n.y * s) }
  let p = CGMutablePath(); p.move(to: at(0, 0)); p.addCurve(to: at(1, 0), control1: at(0.2, 1), control2: at(0.75, 0.8)); p.addCurve(to: at(0, 0), control1: at(0.75, -0.8), control2: at(0.2, -1)); p.closeSubpath()
  let r = CGMutablePath(); r.move(to: at(0.12, 0)); r.addLine(to: at(0.7, 0)); return (p, r) }
func stroke(_ p: CGPath, _ w: CGFloat) -> CGPath { p.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 4) }
func svg(_ p: CGPath) -> String {
  var d = ""; func f(_ q: CGPoint) -> String { String(format: "%.2f %.2f", q.x, q.y) }
  p.applyWithBlock { e in let q = e.pointee.points; switch e.pointee.type {
    case .moveToPoint: d += "M\(f(q[0]))"; case .addLineToPoint: d += "L\(f(q[0]))"
    case .addQuadCurveToPoint: d += "Q\(f(q[0])) \(f(q[1]))"; case .addCurveToPoint: d += "C\(f(q[0])) \(f(q[1])) \(f(q[2]))"
    case .closeSubpath: d += "Z"; @unknown default: break } }
  return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1024\" height=\"1024\" viewBox=\"0 0 1024 1024\"><path fill=\"#FFFBF2\" fill-rule=\"nonzero\" d=\"\(d)\"/></svg>" }
let R = leaf(CGPoint(x: 0.5, y: 0.62), CGPoint(x: 0.88, y: 0.02), 0.34), L = leaf(CGPoint(x: 0.42, y: 0.78), CGPoint(x: 0.1, y: 0.4), 0.42)
let stem = CGMutablePath(); stem.move(to: m(0.5, 0.62)); stem.addLine(to: m(0.5, 1))
let w: CGFloat = 44
func write(_ dir: String, _ layers: [(String, CGPath)], shadow: Double, trans: Double) {
  let a = "\(dir).icon/Assets"; try! FileManager.default.createDirectory(atPath: a, withIntermediateDirectories: true)
  for (n, p) in layers { try! svg(p).write(toFile: "\(a)/\(n).svg", atomically: true, encoding: .utf8) }
  func c(_ r: Int, _ g: Int, _ b: Int) -> String { String(format: "srgb:%.5f,%.5f,%.5f,1.00000", Double(r)/255, Double(g)/255, Double(b)/255) }
  let j: [String: Any] = ["fill-specializations": [["value": ["linear-gradient": [c(0x24,0x55,0x3D), c(0x18,0x3A,0x2A)]]], ["appearance": "dark", "value": ["linear-gradient": [c(0x18,0x3A,0x2A), c(0x0C,0x1F,0x16)]]]],
    "groups": layers.map { n, _ in ["layers": [["image-name": "\(n).svg", "name": n]], "shadow": ["kind": "neutral", "opacity": shadow], "translucency": ["enabled": trans > 0, "value": trans]] as [String: Any] },
    "supported-platforms": ["squares": "shared"]]
  try! JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: "\(dir).icon/icon.json")) }
write(CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon", [("Logo", stroke(R.outline, w).union(stroke(R.rib, w)).union(stroke(L.outline, w)).union(stroke(L.rib, w)).union(stroke(stem, w)))], shadow: 0.5, trans: 0)
