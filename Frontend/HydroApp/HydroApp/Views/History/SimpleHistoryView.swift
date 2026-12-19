import SwiftUI
import Charts

/// Verlauf für den Standardmodus: 7 oder 30 Tage, zwei Kurven („Nährstoffe“, „Wassertemperatur“) mit dünnen
/// Grenzlinien. Laden und Aufbereiten übernimmt dasselbe `HistoryModel` wie die Entwickleransicht.
struct SimpleHistoryView: View {
    @Environment(AppState.self) private var app
    @State private var model: HistoryModel

    init() {
        let model = HistoryModel()
        model.range = .week
        model.selected = Set(SimpleHistoryRules.metrics)
        _model = State(initialValue: model)
    }

    /// Das Gerät meldet einen pH-Sensor (nicht „nicht verbaut“): dann gibt es die dritte Kurve.
    private var phInstalled: Bool { PhRules.isInstalled(app.state?.sensorStatus[.ph]) }
    private var metrics: [Metric] { SimpleHistoryRules.metrics(phInstalled: phInstalled) }

    var body: some View {
        @Bindable var model = model

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Zeitraum", selection: $model.range) {
                    ForEach(SimpleHistoryRules.ranges) { Text(SimpleHistoryRules.rangeTitle($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.large)
                .hapticOnChange(model.range)

                content
            }
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(HerbsColors.paper)
        .navigationTitle(AppSection.simpleHistory.title)
        .onChange(of: phInstalled, initial: true) { _, _ in model.selected = Set(metrics) }
        .task(id: model.key) { await model.run(client: app.client) }
        .refreshable { await model.load(client: app.client, silent: false) }
    }

    @ViewBuilder
    private var content: some View {
        if case .failed(let message) = model.phase {
            HerbsCard {
                VStack(alignment: .leading, spacing: 12) {
                    StatusBadge(.warning, "Verlauf nicht verfügbar")
                    Text(message).font(.hydroBody).foregroundStyle(HydroColors.ink)
                    BigButton("Erneut versuchen", systemImage: "arrow.clockwise", style: .secondary) {
                        Task { await model.load(client: app.client, silent: false) }
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(metrics.enumerated()), id: \.element) { index, metric in
                    card(for: metric).staggeredAppear(index: index)
                }
                Text("Tipp: Mit dem Finger über eine Kurve fahren, dann siehst du den Wert zu dieser Zeit. Lücken bedeuten: Das Gerät hat in dieser Zeit nichts aufgezeichnet.")
                    .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
            }
            .overlay(alignment: .top) {
                if model.phase == .loading { ProgressView().padding(.top, 4) }
            }
        }
    }

    @ViewBuilder
    private func card(for metric: Metric) -> some View {
        // `series`, `window` und `loadedRange` gehören zusammen: Nach einem Zeitraumwechsel bleibt die alte Karte
        // (mit ihrem eigenen Fenster) gedimmt stehen, bis die neuen Daten da sind. So springt das Layout nicht.
        if let series = model.series[metric], let window = model.window, let loaded = model.loadedRange {
            SimpleChartCard(metric: metric, series: series, window: window, range: loaded,
                            threshold: SimpleHistoryRules.threshold(for: metric, thresholds: app.settings?.thresholds,
                                                                    phGuard: app.settings?.phGuard),
                            timeZone: deviceTimeZone)
                .opacity(loaded == model.range ? 1 : 0.4)
                .softChange(loaded == model.range)
        } else {
            HerbsCard {
                VStack(alignment: .leading, spacing: 6) {
                    Text(SimpleHistoryRules.title(for: metric)).font(.herbsCardTitle).foregroundStyle(HydroColors.ink)
                    Text("Lade …").font(.hydroBody).foregroundStyle(HydroColors.inkSecondary)
                }
                .frame(minHeight: 70, alignment: .leading)
            }
        }
    }

    private var deviceTimeZone: TimeZone {
        app.settings.flatMap { TimeZone(identifier: $0.timezone) } ?? .current
    }
}

/// Eine Messgröße mit Abzeichen und Satz; die Grafik ist derselbe `HistoryChart` wie im Entwickler-Verlauf (mit Finger-Auswahl und Alltags-Blase).
private struct SimpleChartCard: View {
    let metric: Metric
    let series: MetricSeries
    let window: ClosedRange<Date>
    let range: HistoryRange
    let threshold: Threshold?
    let timeZone: TimeZone

    private var comfort: (lo: Double?, hi: Double?)? { SimpleHistoryRules.comfortRange(threshold) }

    private var yDomain: ClosedRange<Double>? {
        let points = series.allPoints
        return SimpleHistoryRules.yDomain(dataMin: points.map(\.min).min(), dataMax: points.map(\.max).max(), comfort: comfort)
    }

    var body: some View {
        HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 10) {
                Text(SimpleHistoryRules.title(for: metric)).font(.herbsCardTitle).foregroundStyle(HydroColors.ink)
                if series.isEmpty {
                    StatusBadge(.neutral, "Noch keine Messungen")
                    Text("Für diesen Zeitraum gibt es noch keine Werte.").font(.hydroBody).foregroundStyle(HydroColors.inkSecondary)
                } else {
                    summary
                    chart
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: Zusammenfassung (Symbol + Wort + Farbe)

    @ViewBuilder
    private var summary: some View {
        if let last = series.allPoints.last {
            let verdict = SimpleHistoryRules.verdict(value: last.avg, threshold: threshold)
            VStack(alignment: .leading, spacing: 6) {
                StatusBadge(badge(verdict), SimpleHistoryRules.sentence(for: metric, verdict: verdict))
                Text(valueText(last.avg)).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
            }
        }
    }

    private func badge(_ verdict: SimpleHistoryRules.Verdict) -> StatusBadge.Level {
        switch verdict {
        case .inRange: .good
        case .below, .above: .notice
        case .noRange: .neutral
        }
    }

    private func valueText(_ value: Double) -> String { "Letzter Wert: \(SimpleHistoryRules.plainValue(value, for: metric))" }

    // MARK: Chart

    private var chart: some View {
        VStack(alignment: .leading, spacing: 8) {
            HistoryChart(metric: metric, series: series, window: window, range: range,
                         lower: comfort?.lo, upper: comfort?.hi, yDomain: yDomain, selectable: true,
                         plainValue: { SimpleHistoryRules.plainValue($0, for: metric) }, timeZone: timeZone)
                .accessibilityLabel("Verlauf \(SimpleHistoryRules.title(for: metric))")
                .accessibilityValue(accessibilitySummary)
            legend
        }
    }

    /// Erklärt die gestrichelten Grenzlinien: Strichprobe + Satz (nur mit Grenzen).
    @ViewBuilder
    private var legend: some View {
        if let text = SimpleHistoryRules.legend(for: metric, comfort: comfort) {
            HStack(alignment: .center, spacing: 8) {
                Path { $0.move(to: CGPoint(x: 0, y: 0)); $0.addLine(to: CGPoint(x: 24, y: 0)) }
                    .stroke(.orange.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .frame(width: 24, height: 1)
                    .accessibilityHidden(true)
                Text(text).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var accessibilitySummary: String {
        guard let last = series.allPoints.last else { return "Keine Daten" }
        let verdict = SimpleHistoryRules.verdict(value: last.avg, threshold: threshold)
        return "\(valueText(last.avg)). \(SimpleHistoryRules.sentence(for: metric, verdict: verdict))"
    }
}
