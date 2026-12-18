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
                Picker("Zeitraum", selection: $model.range) {
                    ForEach(HistoryRange.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                metricChips

                content
            }
            .padding()
        }
        // Neues Laden bei jeder Änderung von Zeitraum/Auswahl; der alte Task wird dabei abgebrochen.
        .background(HerbsColors.paper)
        .task(id: model.key) { await model.run(client: app.client) }
        .refreshable { await model.load(client: app.client, silent: false) }
    }

    // MARK: Messgrößen-Auswahl

    private var metricChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(HistoryModel.selectable) { metric in
                    let isOn = model.selected.contains(metric)
                    Button { model.toggle(metric) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                            Text(metric.title)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(isOn ? metric.accent.opacity(0.22) : Color.secondary.opacity(0.12), in: Capsule())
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
        let key = model.key
        if key.metrics.isEmpty {
            ContentUnavailableView("Keine Messgröße gewählt", systemImage: "chart.xyaxis.line",
                                   description: Text("Wähle oben mindestens eine Messgröße."))
        } else if case .failed(let message) = model.phase {
            ContentUnavailableView {
                Label("Verlauf nicht verfügbar", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Erneut versuchen") { Task { await model.load(client: app.client, silent: false) } }
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(key.metrics.enumerated()), id: \.element) { index, metric in
                    card(for: metric).staggeredAppear(index: index)
                }
                footer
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
            if series.isEmpty {
                placeholder(metric, text: "Keine Daten im Zeitraum")
            } else {
                HistoryChartCard(metric: metric, series: series, window: window, range: model.range,
                                 resolution: model.resolvedResolution ?? model.range.resolution,
                                 threshold: app.settings?.thresholds[metric], timeZone: deviceTimeZone)
            }
        } else {
            placeholder(metric, text: "Lade …")
        }
    }

    private func placeholder(_ metric: Metric, text: String) -> some View {
        HerbsCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(metric.title).font(.herbsCardTitle)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(minHeight: 70, alignment: .leading)
        }
    }

    @ViewBuilder
    private var footer: some View {
        if model.loadedRange == model.range, let res = model.resolvedResolution {
            VStack(alignment: .leading, spacing: 2) {
                Text("Auflösung: \(Self.durationText(res)) pro Punkt")
                if res != model.range.resolution {
                    Text("Das Gerät hat die angefragte Auflösung (\(Self.durationText(model.range.resolution))) angehoben.")
                }
                Text("Lücken im Verlauf bedeuten: keine Messwerte aufgezeichnet.")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var deviceTimeZone: TimeZone {
        app.settings.flatMap { TimeZone(identifier: $0.timezone) } ?? .current
    }

    private static func durationText(_ seconds: Int) -> String {
        if seconds % 3600 == 0 { return "\(seconds / 3600) h" }
        if seconds % 60 == 0 { return "\(seconds / 60) min" }
        return "\(seconds) s"
    }
}
