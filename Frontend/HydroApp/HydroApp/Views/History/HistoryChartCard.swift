import SwiftUI
import Charts
import Accessibility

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
                    Text(metric.title).herbsCardTitleStyle().accessibilityAddTraits(.isHeader)
                    if !metric.unit.isEmpty {
                        Text(metric.unit).font(.subheadline).foregroundStyle(HydroColors.inkSecondary)
                    }
                }
                Spacer(minLength: 8)
                summary
            }
            HistoryChart(metric: metric, series: series, window: window, range: range, resolution: resolution,
                         lower: threshold?.min, upper: threshold?.max, selectable: true, timeZone: timeZone)
            if series.shownCount < series.rawCount {
                Text("Vereinfacht: \(series.shownCount) von \(series.rawCount) Punkten")
                    .font(.caption2).foregroundStyle(HydroColors.inkSecondary)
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
                .font(.caption).foregroundStyle(HydroColors.inkSecondary)
                .accessibilityLabel("Bereich \(MetricFormat.number(lo, for: metric)) bis \(MetricFormat.number(hi, for: metric)) \(metric.unit)")
        }
    }
}

/// Feste Zeile über den Kurven: von wann sie sind und ob das letzte Nachladen scheiterte. Der Platz für den längeren
/// Text ist immer reserviert, damit bei einem Aussetzer nichts springt.
struct HistoryStatusLine: View {
    let model: HistoryModel
    let timeZone: TimeZone

    private func text(failed: Bool) -> String {
        guard let loadedAt = model.loadedAt else { return " " }
        let time = SimpleHistoryRules.timeText(loadedAt, now: model.checkedAt, timeZone: timeZone)
        return failed ? "Alter Stand: \(time)" : "Stand: \(time)"
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Text(text(failed: true)).hidden().accessibilityHidden(true)
            Text(text(failed: model.refreshFailed))
                .foregroundStyle(model.refreshFailed ? HydroColors.sunText : HydroColors.inkSecondary)
                .accessibilityLabel((model.refreshFailed ? "Gerade nicht aktualisiert. " : "") + text(failed: model.refreshFailed))
        }
        .font(.hydroCaption)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Gemeinsamer Chart-Baustein beider Verläufe: Linie (Ø), Band (min…max), Lücken als Unterbrechung, Grenzen gestrichelt.
/// `selectable` schaltet die Finger-Auswahl mit Blase ein; `yDomain` überschreibt die automatische Skala.
struct HistoryChart: View {
    /// Höhe jedes Diagramms, auch der Balken und Platzhalter: Beim Umschalten darf nichts springen.
    static let baseHeight: CGFloat = 190
    /// Die Achsenschrift wächst nur bis `xxxLarge`, mehr Höhe brächte nichts und füllte bei größter Schrift den Bildschirm.
    static let maxHeight: CGFloat = 260

    let metric: Metric
    let series: MetricSeries
    let window: ClosedRange<Date>
    let range: HistoryRange
    /// Tatsächliche Bucket-Breite in Sekunden.
    let resolution: Int
    var lower: Double?
    var upper: Double?
    var yDomain: ClosedRange<Double>?
    var selectable = false
    /// Alltagsformat für die Blase (nur Zeitpunkt + Wert, ohne Ø und min…max); `nil` = Entwickler-Blase.
    var plainValue: ((Double) -> String)?
    /// Einfache Ansicht: Linie mit weichem Verlauf darunter, der gute Bereich als zarte Fläche, der letzte Wert ein Punkt, nur diese
    /// Zeitmarken und keine Skala. `nil` = Entwickler-Ansicht mit min…max, Gitter und gestrichelten Grenzen.
    var timeMarks: [HistoryBars.TimeMark]?
    /// Veraltet: alles grau.
    var muted = false
    let timeZone: TimeZone

    @ScaledMetric(relativeTo: .body) private var chartHeight = Self.baseHeight

    @ViewBuilder
    private var scaled: some View {
        if let yDomain { chart.chartYScale(domain: yDomain) } else { chart.chartYScale(domain: .automatic(includesZero: false)) }
    }

    var body: some View {
        scaled
            // Achsenbeschriftung bleibt lesbar, wächst aber nicht über die Diagrammfläche hinaus.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)     // Ausnahme 200 %: Achsen; Werte und Zeitraum stehen groß in der Karte
            .frame(height: min(chartHeight, Self.maxHeight))
            // Neue Daten sofort zeigen: Das Umformen Hunderter Marken in die neue Kurve blockiert den Hauptthread (C45).
            .transaction { $0.animation = nil }
            .drawIn()
    }

    // MARK: Chart

    /// Platz für den Punkt am letzten Wert, sonst schneidet ihn der Rand an.
    private var endPadding: CGFloat { isSimple ? 10 : 0 }
    private var isSimple: Bool { timeMarks != nil }
    private var tint: Color { muted ? HydroColors.inkSecondary : metric.accent }

    private var chart: some View {
        Chart {
            if isSimple, let yDomain, lower != nil || upper != nil {
                RectangleMark(yStart: .value("Untere Grenze", lower ?? yDomain.lowerBound), yEnd: .value("Obere Grenze", upper ?? yDomain.upperBound))
                    .foregroundStyle((muted ? HydroColors.inkSecondary : HydroColors.green).opacity(0.13))
                    .cornerRadius(6)
            }
            ForEach(series.segments) { segment in
                if segment.points.count == 1, let p = segment.points.first {
                    // Einzelpunkt zwischen zwei Lücken: eine Linie hätte nichts zu verbinden.
                    PointMark(x: .value("Zeit", p.t), y: .value(metric.title, p.avg))
                        .foregroundStyle(tint)
                        .symbolSize(30)
                } else {
                    // Ganze Punktliste auf einmal (`AreaPlot`, `LinePlot`) statt einer Marke je Punkt: gleiches Bild, schneller gebaut (C65).
                    let points = plotPoints(segment)
                    AreaPlot(points, x: .value("Zeit", \.t), yStart: .value("Minimum", \.low), yEnd: .value("Maximum", \.high),
                             series: .value("Bereich", \.segment))
                        .foregroundStyle(LinearGradient(colors: [tint.opacity(0.32), tint.opacity(isSimple ? 0 : 0.06)],
                                                        startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LinePlot(points, x: .value("Zeit", \.t), y: .value(metric.title, \.avg), series: .value("Segment", \.segment))
                        .foregroundStyle(tint)
                        .lineStyle(StrokeStyle(lineWidth: isSimple ? 3 : 2.2, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                }
            }

            if !isSimple, let lower { limit("Untere Grenze", lower) }
            if !isSimple, let upper { limit("Obere Grenze", upper) }
            if isSimple, let last = series.allPoints.last {
                PointMark(x: .value("Zeit", last.t), y: .value(metric.title, last.avg)).foregroundStyle(HydroColors.card).symbolSize(170)
                PointMark(x: .value("Zeit", last.t), y: .value(metric.title, last.avg)).foregroundStyle(tint).symbolSize(80)
            }
        }
        .chartXScale(domain: window, range: .plotDimension(endPadding: endPadding))
        .chartXAxis {
            if let timeMarks {
                AxisMarks(values: timeMarks.map(\.date)) { value in
                    // „heute“ steht fast am Rand: rechtsbündig, sonst ragt es bei großer Schrift aus der Karte.
                    let nearEnd = value.as(Date.self).map { window.upperBound.timeIntervalSince($0) < range.duration * 0.08 } ?? false
                    AxisValueLabel(anchor: nearEnd ? .topTrailing : .top, collisionResolution: .disabled) {
                        if timeMarks.indices.contains(value.index) {
                            Text(timeMarks[value.index].text).font(.caption2).foregroundStyle(HydroColors.inkSecondary).fixedSize()
                        }
                    }
                }
            } else {
                AxisMarks(values: xMarks) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 4])).foregroundStyle(HydroColors.inkSecondary.opacity(0.35))
                    AxisValueLabel(format: axisFormat, centered: false).font(.caption2).foregroundStyle(HydroColors.inkSecondary)
                }
            }
        }
        .chartYAxis {
            if !isSimple {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 4])).foregroundStyle(HydroColors.inkSecondary.opacity(0.35))
                    AxisValueLabel().font(.caption2).foregroundStyle(HydroColors.inkSecondary)
                }
            }
        }
        .chartOverlay { proxy in
            if selectable {
                ChartSelectionOverlay(metric: metric, tint: tint, series: series, window: window, endPadding: endPadding,
                                      resolution: resolution, plainValue: plainValue, timeZone: timeZone, proxy: proxy)
            }
        }
        // Ein Element statt der automatischen Teilflächen (deren Text Apple nicht übersetzt); Einzelwerte über den Audiograph.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Verlauf \(plainValue == nil ? metric.title : HomeRules.title(for: metric))")
        .accessibilityValue(accessibilitySummary)
        .accessibilityChartDescriptor(self)
    }

    /// Ein Punkt mit Unter- und Oberkante der Fläche: `AreaPlot` liest nur Eigenschaften, keine Rechnung je Punkt.
    private struct PlotPoint: Identifiable {
        let segment: Int
        let t: Date
        let avg, low, high: Double
        var id: Date { t }
    }

    /// Einfache Ansicht: Fläche von der Linie bis zum Boden. Entwickler-Ansicht: Band von min bis max.
    private func plotPoints(_ segment: SeriesSegment) -> [PlotPoint] {
        segment.points.map { p in
            PlotPoint(segment: segment.id, t: p.t, avg: p.avg, low: isSimple ? yDomain?.lowerBound ?? p.min : p.min, high: isSimple ? p.avg : p.max)
        }
    }

    /// Gestrichelte Grenze der Entwickler-Ansicht.
    private func limit(_ name: String, _ value: Double) -> some ChartContent {
        RuleMark(y: .value(name, value))
            .foregroundStyle(HydroColors.limit)
            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
    }

    private var accessibilitySummary: String {
        let points = series.allPoints
        guard let last = points.last else { return "Keine Daten" }
        // Einfache Ansicht: Wert und Urteil stehen als eigene Elemente davor.
        guard plainValue == nil else { return spokenCore }
        return "Letzter Wert \(MetricFormat.withUnit(last.avg, for: metric)). \(spokenCore)"
    }

    private var spokenCore: String {
        guard let plainValue else { return ChartSpeech.core(series, lower: lower, upper: upper) { MetricFormat.withUnit($0, for: metric) } }
        return ChartSpeech.core(series, lower: lower, upper: upper, format: ValueRules.showsNumber(metric) ? plainValue : nil)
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
}

/// Auswahl über den Kurven: senkrechte Linie, Punkt und Blase. Die Geste hängt an einem leeren Diagramm mit derselben
/// Zeitachse genau über der Zeichenfläche: `chartXSelection` am großen Diagramm rechnet bei jeder Bewegung alle Marken
/// neu (gemessen in C45, Werte in `APP-STATUS.md`).
private struct ChartSelectionOverlay: View {
    let metric: Metric
    let tint: Color
    let series: MetricSeries
    let window: ClosedRange<Date>
    /// Muss zur Zeitachse des großen Diagramms passen, sonst zeigt der Finger auf den falschen Wert.
    let endPadding: CGFloat
    let resolution: Int
    let plainValue: ((Double) -> String)?
    let timeZone: TimeZone
    let proxy: ChartProxy
    @State private var date: Date?

    var body: some View {
        GeometryReader { geo in
            if let anchor = proxy.plotFrame {
                let plot = geo[anchor]
                touchArea.frame(width: plot.width, height: plot.height).position(x: plot.midX, y: plot.midY)
                Group { if let date { marker(at: date, plot) } }.allowsHitTesting(false)
            }
        }
    }

    private var touchArea: some View {
        // Leere Liste statt `Chart {}`: Das gibt es erst ab iOS 27, die App läuft ab iOS 26.
        Chart([SeriesPoint](), id: \.t) { PointMark(x: .value("Zeit", $0.t), y: .value("Wert", $0.avg)) }
            .chartXScale(domain: window, range: .plotDimension(endPadding: endPadding))
            .chartYScale(domain: 0...1)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartXSelection(value: $date)
    }

    @ViewBuilder
    private func marker(at date: Date, _ plot: CGRect) -> some View {
        if let p = series.point(at: date, resolution: resolution) {
            if let x = proxy.position(forX: p.t) {
                line(plot.minX + x, plot)
                if let y = proxy.position(forY: p.avg) {
                    Circle().fill(tint).frame(width: 9, height: 9).position(x: plot.minX + x, y: plot.minY + y)
                }
                ClampedX(x: plot.minX + x) { tooltip(for: p) }
            }
        } else if window.contains(date), let x = proxy.position(forX: date) {
            line(plot.minX + x, plot)
            ClampedX(x: plot.minX + x) { gapTooltip(at: date) }
        }
    }

    private func line(_ x: CGFloat, _ plot: CGRect) -> some View {
        Rectangle().fill(.secondary.opacity(0.5)).frame(width: 1, height: plot.height).position(x: x, y: plot.midY)
    }

    private func timeText(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: MetricFormat.locale, timeZone: timeZone)
            .day().month(.defaultDigits).hour().minute())
    }

    private func tooltip(for p: SeriesPoint) -> some View {
        ChartBubble(time: timeText(p.t), lines: plainValue.map { [$0(p.avg)] } ?? [
            "Ø \(MetricFormat.withUnit(p.avg, for: metric))",
            "\(MetricFormat.number(p.min, for: metric)) … \(MetricFormat.number(p.max, for: metric))",
        ])
    }

    private func gapTooltip(at date: Date) -> some View {
        ChartBubble(time: timeText(date), lines: [plainValue == nil ? "Keine Daten" : "Nichts aufgezeichnet"])
    }
}

/// Blase über dem Diagramm: Zeit, darunter der Wert und klein weitere Zeilen.
struct ChartBubble: View {
    let time: String
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(time).font(.caption2).foregroundStyle(HydroColors.inkSecondary)
            if let value = lines.first { Text(value).font(.caption.bold()) }
            ForEach(lines.dropFirst(), id: \.self) { Text($0).font(.caption2).foregroundStyle(HydroColors.inkSecondary) }
        }
        .padding(6)
        .background(HerbsColors.paper, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(HydroColors.inkSecondary.opacity(0.3), lineWidth: 0.5))
        .foregroundStyle(HydroColors.ink)
    }
}

/// Setzt die Blase oben mittig über `x`, aber nie über den Rand hinaus.
struct ClampedX: Layout {
    let x: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews {
            let width = view.sizeThatFits(.unspecified).width
            let left = min(max(x - width / 2, 0), max(bounds.width - width, 0))
            view.place(at: CGPoint(x: bounds.minX + left, y: bounds.minY), proposal: .unspecified)
        }
    }
}

extension HistoryChart: AXChartDescriptorRepresentable {
    /// Audiograph und „Diagrammdetails“: je lückenfreiem Abschnitt eine Reihe.
    func makeChartDescriptor() -> AXChartDescriptor {
        let points = series.allPoints
        let low = points.map(\.avg).min() ?? 0, high = points.map(\.avg).max() ?? 0
        let start = window.lowerBound.timeIntervalSince1970, end = window.upperBound.timeIntervalSince1970
        let time = Date.FormatStyle(locale: MetricFormat.locale, timeZone: timeZone).day().month(.defaultDigits).hour().minute()
        let format = plainValue ?? { MetricFormat.withUnit($0, for: metric) }
        let x = AXNumericDataAxisDescriptor(title: "Zeit", range: start...max(end, start + 1), gridlinePositions: []) {
            Date(timeIntervalSince1970: $0).formatted(time)
        }
        let y = AXNumericDataAxisDescriptor(title: metric.title, range: low...max(high, low + 1), gridlinePositions: [],
                                            valueDescriptionProvider: format)
        let lines = series.segments.map { segment in
            AXDataSeriesDescriptor(name: series.segments.count > 1 ? "Abschnitt \(segment.id + 1)" : metric.title,
                                   isContinuous: true,
                                   dataPoints: segment.points.map { AXDataPoint(x: $0.t.timeIntervalSince1970, y: $0.avg) })
        }
        return AXChartDescriptor(title: "Verlauf \(metric.title)", summary: spokenCore, xAxis: x, yAxis: y,
                                 additionalAxes: [], series: lines)
    }
}
