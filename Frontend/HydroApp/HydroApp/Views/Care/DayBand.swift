import SwiftUI

/// Tagesband im Zeitplan: wann die Pumpe heute laufen soll, mit Marke für „jetzt“. Zeigt den Plan, keine Messung.
/// Läuft das Wasser, atmet die Marke ruhig (still bei „Bewegung reduzieren“, im Stromsparmodus und außerhalb des Bilds).
struct DayBand: View {
    let runs: [ClosedRange<Double>]
    let marks: [BandMark]
    let now: Double
    let running: Bool
    /// Der Zeitplan ruht gerade (Pause, von Hand an, Notprogramm, leerer Tank): alles blass.
    let resting: Bool

    @State private var paused = false

    var body: some View {
        VStack(spacing: 2) {
            // Das Band steht still, nur die kleine Marke zeichnet sich beim Atmen neu.
            GeometryReader { geo in
                bars
                NowMark(running: running, paused: paused)
                    .position(x: min(max(now * geo.size.width, 9), geo.size.width - 9), y: geo.size.height / 2)
            }
            .frame(height: 28)
            labels
        }
        .decorPause($paused)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Zeitplan heute")
        .accessibilityValue(runs.isEmpty ? "Keine Läufe" : runs.count == 1 ? "Ein Lauf" : "\(runs.count) Läufe")
    }

    private var bars: some View {
        Canvas { context, size in
            let track = CGRect(x: 0, y: size.height / 2 - 4, width: size.width, height: 8)
            context.fill(Path(roundedRect: track, cornerRadius: 4), with: .color(HydroColors.inkSecondary.opacity(0.18)))
            context.clip(to: Path(roundedRect: track, cornerRadius: 4))
            for run in runs {
                let bar = CGRect(x: run.lowerBound * size.width, y: track.minY, width: max((run.upperBound - run.lowerBound) * size.width, 1.5), height: track.height)
                context.fill(Path(bar), with: .color(HydroColors.water.opacity(resting ? 0.3 : run.upperBound <= now ? 0.5 : 1)))
            }
        }
    }

    /// Beginn und Ende des Plans an ihrer Stelle. Stießen beide zusammen (kurzer Plan, große Schrift), steht eine Angabe da: „6 bis 8 Uhr“.
    private var labels: some View {
        Text(" ").frame(maxWidth: .infinity)
            .overlay {
                Canvas { context, size in
                    // Vorab gelesen: Eine Funktion im Canvas gehört nicht zum Hauptthread, `HydroColors` schon.
                    let color = HydroColors.inkSecondary
                    func draw(_ text: GraphicsContext.ResolvedText, at x: Double) {
                        let half = text.measure(in: size).width / 2
                        context.draw(text, at: CGPoint(x: min(max(x * size.width, half), size.width - half), y: size.height / 2))
                    }
                    func label(_ text: String) -> GraphicsContext.ResolvedText { context.resolve(Text(text).foregroundStyle(color)) }
                    guard let first = marks.first, let last = marks.last else { return }
                    let a = label("\(first.hour) Uhr"), b = label("\(last.hour) Uhr")
                    let needed = (a.measure(in: size).width + b.measure(in: size).width) / 2 + 12
                    if (last.at - first.at) * size.width < needed {
                        draw(label("\(first.hour) bis \(last.hour) Uhr"), at: (first.at + last.at) / 2)
                    } else {
                        draw(a, at: first.at)
                        draw(b, at: last.at)
                    }
                }
            }
            .font(.caption)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

/// Marke für „jetzt“, mit Hof, solange Wasser läuft.
private struct NowMark: View {
    let running: Bool
    let paused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !running || reduceMotion || paused)) { timeline in
            let breath = running && !reduceMotion ? (sin(timeline.date.timeIntervalSinceReferenceDate * 2 * .pi / 3) + 1) / 2 : 0
            Canvas { context, size in
                func dot(_ r: Double) -> Path { Path(ellipseIn: CGRect(x: size.width / 2 - r, y: size.height / 2 - r, width: 2 * r, height: 2 * r)) }
                if running { context.fill(dot(11 + 3 * breath), with: .color(HydroColors.water.opacity(0.22))) }
                context.fill(dot(9), with: .color(HydroColors.card))
                context.fill(dot(6.5), with: .color(running ? HydroColors.water : HydroColors.inkSecondary))
            }
        }
        .frame(width: 28, height: 28)
    }
}

#Preview {
    let rows = ScheduleTemplate.normal.schedules()
    let runs = CirculationPlan.dayRuns(rows, on: .now, timeZone: .current)
    VStack(spacing: 24) {
        DayBand(runs: runs, marks: CareRules.bandMarks(rows), now: 0.45, running: true, resting: false)
        DayBand(runs: runs, marks: CareRules.bandMarks(rows), now: 0.45, running: false, resting: true)
    }
    .padding()
}
