import SwiftUI

/// Bild der Kalibrierung: Messbecher mit Dosierschlauch. Rein dekorativ (für VoiceOver verborgen).
/// Der Füllstand zeigt nur den Ablauf der Zeit, nie eine Menge; das sagt der Text darunter auch.
struct MeasuringCup: View {
    enum Fill: Equatable {
        case empty
        /// Füllt sich gleichmäßig in dieser Zeit (s).
        case filling(TimeInterval)
        case full
    }

    let fill: Fill
    /// Schlauch hängt im Becher.
    let hose: Bool
    var done = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var level: CGFloat = 0
    @State private var loaded = false

    /// Zeichenraum; `scaleEffect` passt ihn an den Platz an.
    private static let room = CGSize(width: 200, height: 220)
    private static let cup = CGRect(x: 32, y: 40, width: 136, height: 168)
    private static let top: CGFloat = 0.55

    var body: some View {
        GeometryReader { geo in
            drawing
                .frame(width: Self.room.width, height: Self.room.height)
                .scaleEffect(min(geo.size.width / Self.room.width, geo.size.height / Self.room.height))
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .onChange(of: fill, initial: true) { _, new in show(new) }
        .accessibilityHidden(true)
    }

    private var drawing: some View {
        ZStack(alignment: .topLeading) {
            Circle().fill(HydroColors.brand.opacity(0.10)).frame(width: 200, height: 200).offset(y: 14)
            CupShape().fill(HydroColors.card).cupFrame(Self.cup)
            // Nur `scaleEffect` läuft, die Form wird nicht in jedem Bild neu gerechnet.
            Rectangle().fill(HydroColors.water.opacity(0.55)).scaleEffect(y: level, anchor: .bottom)
                .mask(CupShape()).cupFrame(Self.cup)
            Path { p in
                p.move(to: CGPoint(x: 196, y: 2))
                p.addCurve(to: CGPoint(x: 92, y: 96), control1: CGPoint(x: 120, y: -6), control2: CGPoint(x: 92, y: 20))
            }
            .stroke(HydroColors.inkSecondary, style: StrokeStyle(lineWidth: 6, lineCap: .round))
            .opacity(hose ? 1 : 0).offset(y: hose ? 0 : -16)
            Path { p in
                for (i, y) in stride(from: 72.0, through: 180, by: 27).enumerated() {
                    let right = 166 - 12 * (y - 40) / 168
                    p.move(to: CGPoint(x: right, y: y)); p.addLine(to: CGPoint(x: right - (i % 2 == 0 ? 24 : 15), y: y))
                }
            }
            .stroke(HydroColors.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            CupShape().stroke(HydroColors.ink, style: StrokeStyle(lineWidth: 3.5, lineJoin: .round)).cupFrame(Self.cup)
            Image(systemName: "checkmark.circle.fill").font(.system(size: 52))
                .symbolRenderingMode(.palette).foregroundStyle(HydroColors.onAccent, HydroColors.green)
                .position(x: 160, y: 188)
                .scaleEffect(done || reduceMotion ? 1 : 0.6, anchor: UnitPoint(x: 0.8, y: 0.85)).opacity(done ? 1 : 0)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: hose)
        .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.3), value: done)
    }

    private func show(_ fill: Fill) {
        let still = reduceMotion || !loaded
        loaded = true
        switch fill {
        case .empty: withAnimation(still ? nil : .smooth(duration: 0.5)) { level = 0 }
        case .filling(let seconds): if !reduceMotion { withAnimation(.linear(duration: max(seconds, 1))) { level = Self.top } }
        case .full: withAnimation(still ? nil : .smooth(duration: 0.4)) { level = Self.top }
        }
    }
}

/// Becher, unten schmaler, mit runden Ecken am Boden.
private nonisolated struct CupShape: Shape {
    func path(in r: CGRect) -> Path {
        let inset = r.width * 0.09, corner: CGFloat = 14
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.minX + inset, y: r.maxY), tangent2End: CGPoint(x: r.midX, y: r.maxY), radius: corner)
        p.addArc(tangent1End: CGPoint(x: r.maxX - inset, y: r.maxY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: corner)
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

private extension View {
    func cupFrame(_ r: CGRect) -> some View { frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY) }
}

#Preview {
    HStack {
        MeasuringCup(fill: .empty, hose: false)
        MeasuringCup(fill: .filling(10), hose: true)
        MeasuringCup(fill: .full, hose: false, done: true)
    }
    .frame(height: 220)
}
