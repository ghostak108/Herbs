import SwiftUI

/// Linien-Blätter, die aus der unteren linken Ecke fächern (Ornament der Vorlage). Rechts mit `mirrored`.
private nonisolated struct LeafOrnamentShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        herbsLeafPath(&p, rect: rect, base: CGPoint(x: 0.02, y: 0.98), tip: CGPoint(x: 0.5, y: 0.05), width: 0.22)
        herbsLeafPath(&p, rect: rect, base: CGPoint(x: 0.02, y: 0.98), tip: CGPoint(x: 0.85, y: 0.35), width: 0.2)
        herbsLeafPath(&p, rect: rect, base: CGPoint(x: 0.02, y: 0.98), tip: CGPoint(x: 0.25, y: 0.3), width: 0.2)
        return p
    }
}

struct LeafOrnament: View {
    var size: CGFloat = 160
    var mirrored = false
    /// Linienfarbe (Standard Creme auf Grün; auf hellen Karten Grün).
    var color: Color = HerbsColors.cream
    var opacity = 0.35

    var body: some View {
        LeafOrnamentShape()
            .stroke(color.opacity(opacity), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .scaleEffect(x: mirrored ? -1 : 1)
            .accessibilityHidden(true)
    }
}
