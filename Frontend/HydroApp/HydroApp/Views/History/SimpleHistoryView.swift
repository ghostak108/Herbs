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
                Text("Die gestrichelten Linien zeigen, wo die Werte für deine Pflanzen passen. Lücken bedeuten: Das Gerät hat in dieser Zeit nichts aufgezeichnet.")
                    .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
            }
            .overlay(alignment: .top) {
                if model.phase == .loading { ProgressView().padding(.top, 4) }
            }
        }
    }

    @ViewBuilder
    private func card(for metric: Metric) -> some View {
        // `loadedRange` verhindert, dass nach einem Zeitraumwechsel kurz die alten Daten im neuen Fenster stehen.
        if model.loadedRange == model.range, let series = model.series[metric], let window = model.window {
            SimpleChartCard(metric: metric, series: series, window: window, range: model.range,
                            threshold: SimpleHistoryRules.threshold(for: metric, thresholds: app.settings?.thresholds,
                                                                    phGuard: app.settings?.phGuard),
                            timeZone: deviceTimeZone)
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

/// Eine Messgröße mit Abzeichen und Satz; die Grafik ist derselbe `HistoryChart` wie im Entwickler-Verlauf (ohne Finger-Auswahl).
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

    private func valueText(_ value: Double) -> String {
        switch metric {
        case .waterTempC, .airTempC: "Letzter Wert: \(MetricFormat.number(value, decimals: 0)) °C"
        default: "Letzter Wert: \(MetricFormat.withUnit(value, for: metric))"
        }
    }

    // MARK: Chart

    private var chart: some View {
        HistoryChart(metric: metric, series: series, window: window, range: range,
                     lower: comfort?.lo, upper: comfort?.hi, yDomain: yDomain, timeZone: timeZone)
            .accessibilityLabel("Verlauf \(SimpleHistoryRules.title(for: metric))")
            .accessibilityValue(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        guard let last = series.allPoints.last else { return "Keine Daten" }
        let verdict = SimpleHistoryRules.verdict(value: last.avg, threshold: threshold)
        return "\(valueText(last.avg)). \(SimpleHistoryRules.sentence(for: metric, verdict: verdict))"
    }
}
