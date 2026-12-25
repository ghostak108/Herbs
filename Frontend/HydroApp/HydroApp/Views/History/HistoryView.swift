import SwiftUI

/// Verlauf: Zeitraumwahl, Messgrößen-Auswahl und je Messgröße ein Chart.
/// Daten kommen über `DeviceClient.history` (Auflösung per `res`); Downsampling läuft im Hintergrund.
struct HistoryView: View {
    @Environment(AppState.self) private var app
    @State private var model = HistoryModel()

    var body: some View {
        @Bindable var model = model

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PillPicker(label: "Zeitraum", options: HistoryRange.allCases, selection: $model.sharedRange) { $0.title }

                metricChips

                content
            }
            .padding()
        }
        // Neues Laden bei jeder Änderung von Zeitraum/Auswahl; der alte Task wird dabei abgebrochen.
        .background(HerbsColors.paper)
        .task(id: model.key(device: app.deviceEpoch, timeZone: app.deviceTimeZone)) {
            await model.run(device: app.deviceEpoch, timeZone: app.deviceTimeZone) { app.client }
        }
        .refreshable { await model.load(client: app.client, device: app.deviceEpoch, timeZone: app.deviceTimeZone, force: true) }
    }

    // MARK: Messgrößen-Auswahl

    private var selectable: [Metric] { HistoryModel.selectable(sensors: app.state?.sensorStatus) }
    /// Ohne abgewählte und inzwischen fehlende Sensoren.
    private var shown: [Metric] { selectable.filter(model.selected.contains) }

    private var metricChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(selectable) { metric in
                    let isOn = model.selected.contains(metric)
                    Button { model.toggle(metric) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                            Text(metric.title)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(isOn ? metric.accent.opacity(0.22) : HydroColors.inkSecondary.opacity(0.12), in: Capsule())
                        .overlay(Capsule().stroke(isOn ? metric.accent : .clear, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
    }

    // MARK: Inhalt

    @ViewBuilder
    private var content: some View {
        if shown.isEmpty {
            ContentUnavailableView("Keine Messgröße gewählt", systemImage: "chart.xyaxis.line",
                                   description: Text("Wähle oben mindestens eine Messgröße."))
        } else if let message = model.commonFailure {
            ContentUnavailableView {
                Label("Verlauf nicht verfügbar", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Erneut versuchen") { Task { await model.retry(client: app.client, device: app.deviceEpoch, timeZone: app.deviceTimeZone) } }
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                HistoryStatusLine(model: model, timeZone: app.deviceTimeZone)
                ForEach(Array(shown.enumerated()), id: \.element) { index, metric in
                    card(for: metric).staggeredAppear(index: index)
                }
                footer
            }
            .overlay(alignment: .top) {
                if shown.contains(where: { model.loading.contains($0) && !model.isCurrent($0) }) { ProgressView().padding(.top, 4) }
            }
        }
    }

    @ViewBuilder
    private func card(for metric: Metric) -> some View {
        // Nur der gewählte Zeitraum, sonst stünden nach einem Wechsel kurz die alten Daten da.
        if let chart = model.charts[metric], model.isCurrent(metric) {
            if chart.series.isEmpty {
                placeholder(metric, text: "Keine Daten im Zeitraum")
            } else {
                HistoryChartCard(metric: metric, series: chart.series, window: chart.window, range: chart.range, resolution: chart.resolution,
                                 threshold: PhRules.limits(metric, phGuard: app.settings?.phGuard, threshold: app.settings?.thresholds[metric]),
                                 timeZone: app.deviceTimeZone)
            }
        } else {
            placeholder(metric, text: model.failures[metric] == nil ? "Lade …" : "Noch nicht geladen")
        }
    }

    private func placeholder(_ metric: Metric, text: String) -> some View {
        HerbsCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(metric.title).herbsCardTitleStyle()
                Text(text).font(.subheadline).foregroundStyle(HydroColors.inkSecondary)
            }
            .frame(minHeight: 70, alignment: .leading)
        }
    }

    @ViewBuilder
    private var footer: some View {
        if let res = shown.first(where: model.isCurrent).flatMap({ model.charts[$0]?.resolution }) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Auflösung: \(Self.durationText(res)) pro Punkt")
                if res != model.sharedRange.resolution {
                    Text("Das Gerät hat die angefragte Auflösung (\(Self.durationText(model.sharedRange.resolution))) angehoben.")
                }
                Text("Lücken im Verlauf bedeuten: keine Messwerte aufgezeichnet.")
            }
            .font(.caption).foregroundStyle(HydroColors.inkSecondary)
        }
    }

    private static func durationText(_ seconds: Int) -> String {
        if seconds % 3600 == 0 { return "\(seconds / 3600) h" }
        if seconds % 60 == 0 { return "\(seconds / 60) min" }
        return "\(seconds) s"
    }
}
