import SwiftUI

/// Wasserband für die Pumpenkarte: bei laufender Pumpe wandern zwei Wellen, sonst liegt das Wasser ruhig.
/// Nur Dekoration (für VoiceOver verborgen, den Zustand sagt `StatusBadge`). Bei „Bewegung reduzieren“ steht die
/// Welle still und zeigt trotzdem „Wasser fließt“ durch ihre Form (hohe Welle) gegenüber „Pause“ (flache Linie).
struct WaterFlow: View {
    var running: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if running && !reduceMotion && scenePhase == .active {
                TimelineView(.animation) { timeline in
                    waves(phase: timeline.date.timeIntervalSinceReferenceDate)
                }
            } else {
                waves(phase: 0)
            }
        }
        .frame(height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .background(HydroColors.water.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .softChange(running)
        .accessibilityHidden(true)
    }

    private func waves(phase: Double) -> some View {
        Canvas { context, size in
            let amplitude: Double = running ? 7 : 1.5
            let layers: [(speed: Double, length: Double, opacity: Double, offset: Double)] = [
                (1.4, 1.0, 0.35, 0), (-1.0, 0.7, 0.55, 1.7),
            ]
            for layer in layers {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                var x = 0.0
                while x <= size.width {
                    let angle = (x / size.width) * 2 * .pi * (1.5 / layer.length) + phase * layer.speed + layer.offset
                    path.addLine(to: CGPoint(x: x, y: size.height * 0.5 + sin(angle) * amplitude))
                    x += 3
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                context.fill(path, with: .color(HydroColors.water.opacity(layer.opacity)))
            }
        }
    }
}

#Preview("läuft / Pause") {
    VStack { WaterFlow(running: true); WaterFlow(running: false) }.padding()
}
