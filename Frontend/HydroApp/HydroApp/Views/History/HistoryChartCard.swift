import SwiftUI
import Charts

/// Ein Chart je Messgröße: Linie (Ø), Band (min…max), Lücken als Unterbrechung, Schwellwerte gestrichelt.
struct HistoryChartCard: View {
    let metric: Metric
    let series: MetricSeries
    let window: ClosedRange<Date>
    let range: HistoryRange
    /// Tatsächliche Bucket-Breite in Sekunden.
    let resolution: Int
    let threshold: Threshold?
    let timeZone: TimeZone

    var body: some View {
        HerbsCard(ornament: false) {
          VStack(alignment: .leading, spacing: 8) {
            AdaptiveStack(spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(metric.title).font(.herbsCardTitle)
                    if !metric.unit.isEmpty {
                        Text(metric.unit).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                summary
            }
            HistoryChart(metric: metric, series: series, window: window, range: range, resolution: resolution,
                         lower: threshold?.min, upper: threshold?.max, timeZone: timeZone)
            if series.shownCount < series.rawCount {
                Text("Ausgedünnt (LTTB): \(series.shownCount) von \(series.rawCount) Punkten")
                    .font(.caption2).foregroundStyle(.secondary)
            }
          }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: Kopfzeile

    @ViewBuilder
    private var summary: some View {
        let points = series.allPoints
        if let lo = points.map(\.min).min(), let hi = points.map(\.max).max() {
            Text("\(MetricFormat.number(lo, for: metric)) … \(MetricFormat.number(hi, for: metric))")
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityLabel("Bereich \(MetricFormat.number(lo, for: metric)) bis \(MetricFormat.number(hi, for: metric)) \(metric.unit)")
        }
    }
}

/// Gemeinsamer Chart-Baustein beider Verläufe: Linie (Ø), Band (min…max), Lücken als Unterbrechung, Grenzen gestrichelt.
/// `selectable` schaltet die Finger-Auswahl mit Blase ein (Entwicklermodus); `yDomain` überschreibt die automatische Skala.
struct HistoryChart: View {
    let metric: Metric
    let series: MetricSeries
    let window: ClosedRange<Date>
    let range: HistoryRange
    /// Tatsächliche Bucket-Breite in Sekunden.
    var resolution = 0
    var lower: Double?
    var upper: Double?
    var yDomain: ClosedRange<Double>?
    var selectable = false
    /// Alltagsformat für die Blase (nur Zeitpunkt + Wert, ohne Ø und min…max); `nil` = Entwickler-Blase.
    var plainValue: ((Double) -> String)?
    let timeZone: TimeZone

    @State private var selectedDate: Date?
    @ScaledMetric(relativeTo: .body) private var chartHeight: CGFloat = 190

    private enum Selection {
        case point(SeriesPoint)
        case gap(Date)
    }

    /// Nächster Punkt innerhalb eines Segments; außerhalb aller Segmente (Lücke) ein `.gap`.
    private var selection: Selection? {
        guard let date = selectedDate else { return nil }
        let margin = TimeInterval(resolution)
        for segment in series.segments {
            guard let first = segment.points.first, let last = segment.points.last else { continue }
            if date >= first.t.addingTimeInterval(-margin / 2), date <= last.t.addingTimeInterval(margin) {
                let nearest = segment.points.min { abs($0.t.timeIntervalSince(date)) < abs($1.t.timeIntervalSince(date)) }
                if let nearest { return .point(nearest) }
            }
        }
        return window.contains(date) ? .gap(date) : nil
    }

    @ViewBuilder
    private var scaled: some View {
        if let yDomain { chart.chartYScale(domain: yDomain) } else { chart.chartYScale(domain: .automatic(includesZero: false)) }
    }

    @ViewBuilder
    private var selectableChart: some View {
        if selectable { scaled.chartXSelection(value: $selectedDate) } else { scaled }
    }

    var body: some View {
        selectableChart
            // Achsenbeschriftung bleibt lesbar, wächst aber nicht über die Diagrammfläche hinaus.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(height: chartHeight)
            .drawIn()
    }

    // MARK: Chart

    private var chart: some View {
        Chart {
            ForEach(series.segments) { segment in
                if segment.points.count == 1, let p = segment.points.first {
                    // Einzelpunkt zwischen zwei Lücken: eine Linie hätte nichts zu verbinden.
                    PointMark(x: .value("Zeit", p.t), y: .value(metric.title, p.avg))
                        .foregroundStyle(metric.accent)
                        .symbolSize(30)
                } else {
                    ForEach(segment.points) { p in
                        AreaMark(x: .value("Zeit", p.t),
                                 yStart: .value("Minimum", p.min), yEnd: .value("Maximum", p.max),
                                 series: .value("Bereich", segment.id))
                            .foregroundStyle(LinearGradient(colors: [metric.accent.opacity(0.32), metric.accent.opacity(0.06)],
                                                            startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                    }
                    ForEach(segment.points) { p in
                        LineMark(x: .value("Zeit", p.t), y: .value(metric.title, p.avg),
                                 series: .value("Segment", segment.id))
                            .foregroundStyle(metric.accent)
                            .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                            .interpolationMethod(.monotone)
                    }
                }
            }

            if let min = lower {
                RuleMark(y: .value("Untere Grenze", min))
                    .foregroundStyle(.orange.opacity(0.75))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            if let max = upper {
                RuleMark(y: .value("Obere Grenze", max))
                    .foregroundStyle(.orange.opacity(0.75))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }

            if let selection {
                switch selection {
                case .point(let p):
                    RuleMark(x: .value("Auswahl", p.t))
                        .foregroundStyle(.secondary.opacity(0.5))
                        .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            tooltip(for: p)
                        }
                    PointMark(x: .value("Auswahl", p.t), y: .value(metric.title, p.avg))
                        .foregroundStyle(metric.accent)
                        .symbolSize(60)
                case .gap(let date):
                    RuleMark(x: .value("Auswahl", date))
                        .foregroundStyle(.secondary.opacity(0.5))
                        .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            gapTooltip(at: date)
                        }
                }
            }
        }
        .chartXScale(domain: window)
        .chartXAxis {
            AxisMarks(values: xMarks) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 4])).foregroundStyle(HydroColors.inkSecondary.opacity(0.35))
                AxisValueLabel(format: axisFormat, centered: false).font(.caption2).foregroundStyle(HydroColors.inkSecondary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 4])).foregroundStyle(HydroColors.inkSecondary.opacity(0.35))
                AxisValueLabel().font(.caption2).foregroundStyle(HydroColors.inkSecondary)
            }
        }
        .accessibilityLabel("Verlauf \(metric.title)")
        .accessibilityValue(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        let points = series.allPoints
        guard let last = points.last else { return "Keine Daten" }
        let gaps = max(series.segments.count - 1, 0)
        let gapText = gaps > 0 ? " \(gaps) Lücke\(gaps == 1 ? "" : "n")." : ""
        return "Letzter Wert \(MetricFormat.withUnit(last.avg, for: metric)).\(gapText)"
    }

    // MARK: Zeitformate (Zeitzone des Geräts)

    /// Wochenfenster: jeder zweite Tag, sonst überlappen die Beschriftungen bei großer Schrift.
    private var xMarks: AxisMarkValues { range == .week ? .stride(by: .day, count: 2) : .automatic(desiredCount: 4) }

    private var axisFormat: Date.FormatStyle {
        let base = Date.FormatStyle(locale: MetricFormat.locale, timeZone: timeZone)
        switch range {
        case .hour, .day: return base.hour().minute()
        case .week: return base.weekday(.abbreviated).day()
        case .month: return base.day().month(.defaultDigits)
        }
    }

    private func timeText(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: MetricFormat.locale, timeZone: timeZone)
            .day().month(.defaultDigits).hour().minute())
    }

    private func tooltip(for p: SeriesPoint) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(timeText(p.t)).font(.caption2).foregroundStyle(.secondary)
            if let plainValue {
                Text(plainValue(p.avg)).font(.caption.bold())
            } else {
                Text("Ø \(MetricFormat.withUnit(p.avg, for: metric))").font(.caption.bold())
                Text("\(MetricFormat.number(p.min, for: metric)) … \(MetricFormat.number(p.max, for: metric))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(6)
        .background(HerbsColors.paper, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(HydroColors.inkSecondary.opacity(0.3), lineWidth: 0.5))
        .foregroundStyle(HydroColors.ink)
    }

    private func gapTooltip(at date: Date) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(timeText(date)).font(.caption2).foregroundStyle(.secondary)
            Text(plainValue == nil ? "Keine Daten" : "Nichts aufgezeichnet").font(.caption.bold())
        }
        .padding(6)
        .background(HerbsColors.paper, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(HydroColors.inkSecondary.opacity(0.3), lineWidth: 0.5))
        .foregroundStyle(HydroColors.ink)
    }
}
