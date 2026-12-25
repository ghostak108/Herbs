import SwiftUI

/// Verlauf für den Standardmodus: je Messgröße eine Karte mit Ampel, einem kurzen Satz, Diagramm und eigenem Zeitraum.
/// Laden und Aufbereiten übernimmt dasselbe `HistoryModel` wie die Entwickleransicht.
struct SimpleHistoryView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = HistoryModel(selected: Set(SimpleHistoryRules.metrics), standardRange: .week, defaults: .standard)

    /// Diagramme nach gemeldeten Sensoren: Lufttemperatur, Luftfeuchte und Licht gibt es nur, wenn das Gerät den Sensor meldet.
    private var metrics: [Metric] { SimpleHistoryRules.metrics(sensors: app.state?.sensorStatus) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HistoryIntro(model: model, timeZone: app.deviceTimeZone)
                    content
                }
                .padding()
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .task(id: app.historyTarget) {
                guard let target = app.historyTarget else { return }
                // Kurz warten, bis der Tab steht. Jeder Zustand einer Karte ist gleich hoch, deshalb stimmt das Ziel auch vor dem Laden.
                try? await Task.sleep(for: .seconds(0.15))
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) { proxy.scrollTo(target, anchor: UnitPoint(x: 0.5, y: 0.03)) }
                app.historyTarget = nil
            }
        }
        .background(HerbsColors.paper)
        .navigationTitle(AppSection.simpleHistory.title)
        .onChange(of: metrics, initial: true) { _, _ in model.selected = Set(metrics) }
        .task(id: model.key(device: app.deviceEpoch, timeZone: app.deviceTimeZone)) {
            await model.run(device: app.deviceEpoch, timeZone: app.deviceTimeZone) { app.client }
        }
        .refreshable { await model.load(client: app.client, device: app.deviceEpoch, timeZone: app.deviceTimeZone, force: true) }
    }

    @ViewBuilder
    private var content: some View {
        if let message = model.commonFailure {
            HerbsCard(ornament: false) {
                VStack(alignment: .leading, spacing: 12) {
                    StatusLine(level: .warning, text: "Verlauf nicht verfügbar")
                    Text(message).font(.hydroBody).foregroundStyle(HydroColors.ink)
                    RetryButton(model: model)
                }
            }
        } else {
            ForEach(Array(metrics.enumerated()), id: \.element) { index, metric in
                SimpleHistoryCard(metric: metric, model: model).staggeredAppear(index: index)
            }
        }
    }
}

/// Ein Satz unter dem Seitentitel. Scheitert das Nachladen, steht an derselben Stelle, von wann die Diagramme sind.
private struct HistoryIntro: View {
    let model: HistoryModel
    let timeZone: TimeZone

    private var oldText: String? {
        guard model.refreshFailed, let loadedAt = model.loadedAt else { return nil }
        return "Alter Stand: \(SimpleHistoryRules.timeText(loadedAt, now: model.checkedAt, timeZone: timeZone))"
    }

    var body: some View {
        PageIntro(text: "So ging es deinen Kräutern zuletzt.", notice: oldText, spokenPrefix: "Gerade nicht aktualisiert. ")
    }
}

private struct RetryButton: View {
    @Environment(AppState.self) private var app
    let model: HistoryModel

    var body: some View {
        Button("Erneut versuchen", systemImage: "arrow.clockwise") {
            Task { await model.retry(client: app.client, device: app.deviceEpoch, timeZone: app.deviceTimeZone) }
        }
        .buttonStyle(PillButtonStyle(kind: .soft))
    }
}

/// Alte Karte wird erst blass, wenn das Laden spürbar dauert; bei schneller Antwort flackert nichts.
private struct DimWhileLoading: ViewModifier {
    let loading: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : loading ? .easeInOut(duration: 0.3).delay(0.3) : .easeOut(duration: 0.2)) { $0.opacity(loading ? 0.4 : 1) }
    }
}

/// Eine Messgröße: Kopf, Diagramm, Zeitraum. Jeder Zustand (lädt, gescheitert, leer) füllt denselben Platz.
private struct SimpleHistoryCard: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let metric: Metric
    let model: HistoryModel
    /// Auswahl der Punkte; das Modell folgt, sobald die Pille angekommen ist.
    @State private var range: HistoryRange
    @ScaledMetric(relativeTo: .body) private var chartHeight = HistoryChart.baseHeight

    init(metric: Metric, model: HistoryModel) {
        self.metric = metric
        self.model = model
        _range = State(initialValue: model.range(for: metric))
    }

    private var title: String { SimpleHistoryRules.title(for: metric) }
    private var threshold: Threshold? { app.settings?.thresholds[metric] }
    private var failure: String? { model.isCurrent(metric) ? nil : model.failures[metric] }

    var body: some View {
        let status = status
        HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 12) {
                StatusHeader(title: title, status: .init(level: badgeLevel(status.level), word: status.word, rest: status.rest, symbol: status.symbol))
                plot(isOld: status.isOld)
                DotPicker(label: "Zeitraum \(title)", options: SimpleHistoryRules.ranges, selection: $range, title: SimpleHistoryRules.rangeTitle)
                    .hapticOnChange(range)
                    .padding(.vertical, -6)
            }
        }
        .accessibilityElement(children: .contain)
        .task(id: range) {
            // Ein neues Diagramm zu bauen hält den Hauptthread kurz an; die Pille würde sonst erst danach losgleiten.
            guard range != model.range(for: metric) else { return }
            if !reduceMotion { try? await Task.sleep(for: .seconds(0.3)) }
            if !Task.isCancelled { model.setRange(range, for: metric) }
        }
    }

    private var status: HistoryStatus {
        if failure != nil { return .failed }
        guard let chart = model.charts[metric] else { return .loading }
        guard let last = chart.series.allPoints.last else { return .empty }
        return SimpleHistoryRules.status(for: metric, last: last, threshold: threshold, sensor: app.state?.sensorStatus[metric],
                                         resolution: chart.resolution, data: app.dataStatus, now: model.checkedAt, timeZone: app.deviceTimeZone)
    }

    @ViewBuilder
    private func plot(isOld: Bool) -> some View {
        if let failure {
            filler {
                Text(failure).font(.hydroBody).foregroundStyle(HydroColors.ink)
                RetryButton(model: model)
            }
        } else if let chart = model.charts[metric] {
            let isEmpty = chart.series.isEmpty
            // Nach einem Wechsel bleibt das alte Diagramm mit seinem eigenen Fenster gedimmt stehen, bis das neue da ist.
            // Grau erst, wenn wirklich alt: Beim kurzen Auffrischen nach der Rückkehr in die App würde sonst jedes Diagramm zweimal neu gebaut.
            SimpleChart(metric: metric, chart: chart, threshold: isEmpty ? nil : threshold, muted: isOld && app.dataStatus != .updating, timeZone: app.deviceTimeZone)
                .equatable()
                .overlay {
                    if isEmpty {
                        BalancedText { Text("Sobald das Gerät misst, siehst du hier den Verlauf.").multilineTextAlignment(.center) }
                            .font(.subheadline).foregroundStyle(HydroColors.inkSecondary).dynamicTypeSize(...DynamicTypeSize.accessibility2)
                            .frame(maxWidth: 260).padding(.bottom, 24)
                    }
                }
                .modifier(DimWhileLoading(loading: !model.isCurrent(metric)))
        } else {
            filler { EmptyView() }
        }
    }

    private func filler(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .frame(maxWidth: .infinity, minHeight: min(chartHeight, HistoryChart.maxHeight), alignment: .topLeading)
    }
}

/// Das Diagramm selbst: Balken oder Kurve. `Equatable`, damit ein Wechsel auf einer anderen Karte es nicht neu baut.
private struct SimpleChart: View, Equatable {
    let metric: Metric
    let chart: HistoryModel.LoadedChart
    let threshold: Threshold?
    let muted: Bool
    let timeZone: TimeZone

    var body: some View {
        if SimpleHistoryRules.showsBars(metric) {
            HistoryBarChart(bars: chart.bars, range: chart.range, threshold: threshold, now: chart.loadedAt, timeZone: timeZone, muted: muted)
        } else {
            let comfort = SimpleHistoryRules.comfortRange(threshold)
            let points = chart.series.allPoints
            HistoryChart(metric: metric, series: chart.series, window: chart.window, range: chart.range, resolution: chart.resolution,
                         lower: comfort?.lo, upper: comfort?.hi,
                         yDomain: SimpleHistoryRules.yDomain(dataMin: points.map(\.avg).min(), dataMax: points.map(\.avg).max(), comfort: comfort) ?? 0...1,
                         selectable: true, plainValue: { ValueRules.reading($0, for: metric, threshold: threshold) },
                         timeMarks: HistoryBars.timeMarks(range: chart.range, now: chart.loadedAt, timeZone: timeZone), muted: muted, timeZone: timeZone)
        }
    }
}
