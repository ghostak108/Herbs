import SwiftUI

/// Hintergrund von Willkommen (C51): die Landschaft der Startseite bei Nacht, mit denselben Hügelfarben wie die dunkle Bühne.
/// So führt sie ohne Bruch in die Einrichtung. Steht still.
struct HerbsBackground: View {
    var body: some View {
        let look = PlantHero.Look(.good, dark: true)
        let halo = HerbsColors.cream, back = look.back.color, front = look.front.color, ground = HerbsColors.greenDeep
        LinearGradient(colors: [HerbsColors.green, HerbsColors.greenDeep], startPoint: .top, endPoint: .bottom)
            .overlay {
                Canvas { context, size in
                    let (w, h) = (size.width, size.height)
                    // Lichthof um Logo und Namen; an der Höhe begrenzt, damit er im niedrigen Mac-Fenster nicht anschneidet.
                    let radius = min(w * 0.42, h * 0.26, 260), center = CGPoint(x: w / 2, y: h * 0.42)
                    for (scale, opacity) in [(1.35, 0.035), (1.0, 0.05)] {
                        let r = radius * scale
                        context.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)), with: .color(halo.opacity(opacity)))
                    }
                    func hill(_ y: CGFloat, _ height: CGFloat, _ phase: CGFloat) -> Path {
                        var path = Path()
                        path.move(to: CGPoint(x: 0, y: h))
                        for i in 0...48 {
                            let u = CGFloat(i) / 48
                            path.addLine(to: CGPoint(x: u * w, y: y + height * sin(u * 4.2 + phase)))
                        }
                        path.addLine(to: CGPoint(x: w, y: h)); path.closeSubpath()
                        return path
                    }
                    context.fill(hill(h * 0.68, 18, 0.6), with: .color(front))
                    context.fill(hill(h * 0.74, 14, 3.4), with: .color(back))
                    var crest = Path()
                    crest.move(to: CGPoint(x: 0, y: h)); crest.addLine(to: CGPoint(x: 0, y: h * 0.86))
                    crest.addQuadCurve(to: CGPoint(x: w, y: h * 0.86), control: CGPoint(x: w / 2, y: h * 0.72))
                    crest.addLine(to: CGPoint(x: w, y: h)); crest.closeSubpath()
                    context.fill(crest, with: .color(ground))
                }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}
