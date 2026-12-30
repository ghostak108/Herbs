import SwiftUI
import Charts
import Accessibility

/// Nährstoffe als Balken (Swift Charts): Höhe ab null, Farbe nach der Ampel des Durchschnitts, grüne Fläche = guter Bereich.
/// Ein noch nicht voller Abschnitt ist blass und gestrichelt, ein leerer bleibt frei. Ganz ohne Werte stehen nur flache Platzhalter da.
struct HistoryBarChart: View {
    let bars: [HistoryBar]
    let range: HistoryRange
    let threshold: Threshold?
    /// Ladezeitpunkt, für „heute“.
    let now: Date
    let timeZone: TimeZone
    /// Veraltet: alles grau.
    var muted = false

    @ScaledMetric(relativeTo: .body) private var height = HistoryChart.baseHeight

    private var title: String { HomeRules.title(for: .ecMsCm) }
    private var top: Double { HistoryBars.top(bars, threshold: threshold) }

    var body: some View {
        chart
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)     // Ausnahme 200 %: Achsen; Werte und Zeitraum stehen groß in der Karte
            .frame(height: min(height, HistoryChart.maxHeight))
            .transaction { $0.animation = nil }
            .drawIn()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Verlauf \(title)")
            .accessibilityValue(HistoryBars.speech(bars, range: range, threshold: threshold))
            .accessibilityChartDescriptor(self)
    }

    private var chart: some View {
        Chart {
            if threshold?.min != nil || threshold?.max != nil {
                RectangleMark(yStart: .value("Untere Grenze", threshold?.min ?? 0), yEnd: .value("Obere Grenze", threshold?.max ?? top))
                    .foregroundStyle((muted ? HydroColors.inkSecondary : HydroColors.green).opacity(0.13))
                    .cornerRadius(6)
            }
            ForEach(bars) { bar in
                if let average = bar.average {
                    RectangleMark(xStart: .value("Beginn", Double(bar.id) + Self.gap), xEnd: .value("Ende", Double(bar.id + 1) - Self.gap),
                                  yStart: .value("Null", 0), yEnd: .value(title, average))
                        .foregroundStyle(look(average).fill.opacity(bar.isPartial ? 0.3 : muted ? 0.7 : 1))
                        .clipShape(Self.shape)
                }
            }
        }
        .chartXScale(domain: 0...Double(max(bars.count, 1)))
        .chartYScale(domain: 0...top)
        .chartYAxis(.hidden)
        .chartXAxis {
            // Alle Plätze als Marken, Text nur unter manchen: `centered` setzt ihn mittig zwischen zwei Marken, also unter den Balken.
            let labelled = HistoryBars.labelled(range)
            AxisMarks(values: (0...bars.count).map(Double.init)) { value in
                AxisValueLabel(centered: true, collisionResolution: .disabled) {
                    if labelled.contains(value.index), value.index < bars.count {
                        Text(HistoryBars.label(bars[value.index], range: range, now: now, timeZone: timeZone))
                            .font(.caption2).foregroundStyle(HydroColors.inkSecondary).fixedSize()
                    }
                }
            }
        }
        .chartOverlay { proxy in edges(proxy) }
        .chartOverlay { proxy in BarSelection(bars: bars, range: range, threshold: threshold, timeZone: timeZone, proxy: proxy) }
    }

    /// Ein eigener Platz je Abschnitt (0, 1, 2 …) statt der Uhrzeit: So sind alle Balken gleich breit, auch bei der Zeitumstellung. `RectangleMark`
    /// statt `BarMark`, weil ein `BarMark` auf einer Zahlenachse keine Breite relativ zum Abstand kennt. Mit Text als Achse zeigt Swift Charts
    /// immer alle Beschriftungen.
    private static let gap = 0.16
    private static let shape = UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4, style: .continuous)

    /// Kante um angebrochene und gelbe Balken; Marken selbst lassen sich nicht umranden.
    private func edges(_ proxy: ChartProxy) -> some View {
        GeometryReader { geo in
            if let anchor = proxy.plotFrame {
                let plot = geo[anchor], step = plot.width / CGFloat(max(bars.count, 1))
                let isEmpty = bars.allSatisfy { $0.average == nil }
                ForEach(bars) { bar in
                    if isEmpty {
                        Capsule().fill(HydroColors.inkSecondary.opacity(0.25)).frame(width: step * (1 - 2 * Self.gap), height: 5)
                            .position(x: plot.minX + (CGFloat(bar.id) + 0.5) * step, y: plot.maxY - 2.5)
                    } else if let average = bar.average, bar.isPartial || look(average).needsEdge, let y = proxy.position(forY: average) {
                        Self.shape.strokeBorder(look(average).edge, style: StrokeStyle(lineWidth: 1.3, dash: bar.isPartial ? [3, 2.5] : []))
                            .frame(width: step * (1 - 2 * Self.gap), height: max(plot.height - y, 0))
                            .position(x: plot.minX + (CGFloat(bar.id) + 0.5) * step, y: plot.minY + (plot.height + y) / 2)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// Gelb auf Weiß hat zu wenig Kontrast (unter 3 : 1), deshalb eine dunkle Kante.
    private func look(_ average: Double) -> (fill: Color, edge: Color, needsEdge: Bool) {
        guard !muted else { return (HydroColors.inkSecondary, HydroColors.inkSecondary, false) }
        return switch ValueRules.verdict(average, for: .ecMsCm, threshold: threshold).level {
        case .good, .settling: (HydroColors.green, HydroColors.green, false)
        case .notice: (HydroColors.sun, HydroColors.sunText, true)
        case .action: (HydroColors.alert, HydroColors.alert, false)
        case .unknown: (Metric.ecMsCm.accent, Metric.ecMsCm.accent, false)
        }
    }
}

/// Finger-Auswahl: wie bei den Kurven über ein leeres Diagramm genau über der Zeichenfläche (`ChartSelectionOverlay`).
private struct BarSelection: View {
    let bars: [HistoryBar]
    let range: HistoryRange
    let threshold: Threshold?
    let timeZone: TimeZone
    let proxy: ChartProxy
    @State private var place: Double?

    var body: some View {
        GeometryReader { geo in
            if let anchor = proxy.plotFrame, !bars.isEmpty {
                let plot = geo[anchor]
                Chart([SeriesPoint](), id: \.t) { PointMark(x: .value("Abschnitt", $0.avg), y: .value("Wert", $0.avg)) }
                    .chartXScale(domain: 0...Double(bars.count))
                    .chartYScale(domain: 0...1)
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .chartXSelection(value: $place)
                    .frame(width: plot.width, height: plot.height).position(x: plot.midX, y: plot.midY)
                Group { if let place, let bar = bar(at: place) { marker(bar, plot) } }.allowsHitTesting(false)
            }
        }
    }

    private func bar(at place: Double) -> HistoryBar? {
        guard place >= 0, place <= Double(bars.count) else { return nil }
        return bars[min(Int(place), bars.count - 1)]
    }

    @ViewBuilder
    private func marker(_ bar: HistoryBar, _ plot: CGRect) -> some View {
        let x = plot.minX + (CGFloat(bar.id) + 0.5) / CGFloat(bars.count) * plot.width
        Rectangle().fill(.secondary.opacity(0.5)).frame(width: 1, height: plot.height).position(x: x, y: plot.midY)
        ClampedX(x: x) {
            ChartBubble(time: HistoryBars.spanText(bar, range: range, timeZone: timeZone), lines: [
                bar.average.map { ValueRules.reading($0, for: .ecMsCm, threshold: threshold) + (bar.isPartial ? " (nicht vollständig)" : "") } ?? "Nichts aufgezeichnet",
            ])
        }
    }
}

extension HistoryBarChart: AXChartDescriptorRepresentable {
    /// Audiograf: ein Ton je Balken; leere Abschnitte haben keinen.
    func makeChartDescriptor() -> AXChartDescriptor {
        let filled = bars.compactMap { bar in bar.average.map { (HistoryBars.spanText(bar, range: range, timeZone: timeZone), $0) } }
        let x = AXCategoricalDataAxisDescriptor(title: "Zeit", categoryOrder: bars.map { HistoryBars.spanText($0, range: range, timeZone: timeZone) })
        let y = AXNumericDataAxisDescriptor(title: title, range: 0...top, gridlinePositions: []) { ValueRules.reading($0, for: .ecMsCm, threshold: threshold) }
        return AXChartDescriptor(title: "Verlauf \(title)", summary: HistoryBars.speech(bars, range: range, threshold: threshold), xAxis: x, yAxis: y,
                                 additionalAxes: [], series: [AXDataSeriesDescriptor(name: title, isContinuous: false,
                                                                                    dataPoints: filled.map { AXDataPoint(x: $0.0, y: $0.1) })])
    }
}
