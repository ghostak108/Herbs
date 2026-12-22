import SwiftUI

/// Dashboard: Verbindungsstatus, Alarme, Live-Kacheln der Messgrößen und Pumpenstatus.
/// Liest nur aus `AppState`; Bewertung/Farben kommen aus `TileAssessor` (Schwellwerte aus den Einstellungen).
struct DashboardView: View {
    @Environment(AppState.self) private var app
    @AppStorage("levelDisplayMode") private var levelMode: LevelDisplayMode = .switchOnly

    /// Reihenfolge der Kacheln.
    private let tileOrder: [Metric] = [.waterTempC, .ecMsCm, .ph, .levelPct, .airTempC, .airHumidityPct, .lux]
    /// Mindestbreite einer Kachel wächst mit der Schriftgröße: bei großer Schrift entsteht eine einzige Spalte.
    @ScaledMetric(relativeTo: .body) private var tileMinWidth: CGFloat = 165
    private var columns: [GridItem] { [GridItem(.adaptive(minimum: tileMinWidth), spacing: 12, alignment: .top)] }

    var body: some View {
        Group {
            if let state = app.state {
                content(state)
            } else {
                NoConnectionView()
            }
        }
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Menu {
                    Picker("Füllstand anzeigen als", selection: $levelMode) {
                        ForEach(LevelDisplayMode.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    Label("Anzeige", systemImage: "slider.horizontal.3")
                }
            }
            #if DEBUG
            ToolbarItem(placement: .automatic) { DebugFaultMenu() }
            #endif
        }
    }

    private func content(_ state: DeviceState) -> some View {
        let current = app.dataStatus == .current
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ConnectionBanner(connection: app.connection, isSimulated: app.isSimulated, status: app.dataStatus,
                                 cause: app.lastError?.germanMessage, state: state, lastDataAt: app.lastDataAt, deviceName: app.settings?.deviceName ?? app.deviceInfo?.deviceName)

                Group {
                AlarmSection(alarms: state.alarms)

                BalancedGrid(minWidth: tileMinWidth) {
                    ForEach(tileOrder) { metric in
                        MetricTile(
                            metric: metric,
                            value: state.measurements[metric],
                            assessment: TileAssessor.assess(
                                metric: metric,
                                value: state.measurements[metric],
                                status: state.sensorStatus[metric],
                                threshold: app.settings?.thresholds[metric],
                                alarms: state.alarms).asOf(app.dataStatus),
                            levelMode: levelMode,
                            threshold: app.settings?.thresholds[metric])
                    }
                }

                Text("Pumpen").herbsCardTitleStyle().foregroundStyle(HydroColors.ink)
                LazyVGrid(columns: columns, spacing: 12) {
                    CirculationCard(circulation: state.actuators.circulation)
                    DosingCard(dosing: state.actuators.dosing, maxPerHourMl: app.settings?.dosing.maxPerHourMl)
                }

                DeviceFooter(state: state)
                }
                // Nicht frisch: nur der letzte Stand, deshalb abgeblendet. Die Anzeige darüber sagt, warum.
                .opacity(current ? 1 : 0.55)
            }
            .padding()
            .animation(.default, value: current)
        }
        .background(HerbsColors.paper)
    }
}

/// Verbindungsstatus mit Hinweis auf den Stand der Daten.
private struct ConnectionBanner: View {
    let connection: ConnectionStatus
    let isSimulated: Bool
    let status: DataStatus
    /// Technische Ursache, nur bei „gestört“ gezeigt (das Dashboard gehört zum Entwicklermodus).
    let cause: String?
    let state: DeviceState
    let lastDataAt: Date?
    let deviceName: String?

    private var tint: Color {
        switch connection {
        case .live where isSimulated: HydroColors.indigo
        case .live: .green
        case .restOnly, .faulty: .orange
        case .disconnected: .red
        }
    }

    private var text: String {
        if status == .updating { return "Werte werden aktualisiert" }
        if status == .outdated { return "Verbunden, aber keine neuen Werte" }
        return switch connection {
        case .live: isSimulated ? "Simuliertes Gerät, keine echten Werte" : "Live verbunden"
        case .restOnly: (isSimulated ? "Simuliert, nur" : "Nur") + " REST: Werte aktualisieren alle 5 s"
        case .faulty: (isSimulated ? "Simuliert, gestört" : "Gestört") + ": Zustand nicht lesbar, letzter bekannter Stand"
        case .disconnected: (isSimulated ? "Simuliert, getrennt" : "Getrennt") + ": letzter bekannter Stand"
        }
    }

    private var symbol: String {
        switch connection {
        case .live where isSimulated: "wand.and.stars"
        case .live: "dot.radiowaves.left.and.right"
        case .restOnly: "network"
        case .faulty: "exclamationmark.triangle"
        case .disconnected: "wifi.slash"
        }
    }

    private var statusLabel: some View {
        Label(text, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(tint)
    }

    @ViewBuilder private var nameLabel: some View {
        if let deviceName { Text(deviceName).font(.subheadline).foregroundStyle(.secondary) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    statusLabel
                    Spacer()
                    nameLabel
                }
                VStack(alignment: .leading, spacing: 2) {
                    statusLabel
                    nameLabel
                }
            }
            // E4: Ohne Verbindung genügt „Stand vor X Min“; die Uhrzeit des letzten Zustands würde es doppelt sagen.
            if status != .current {
                StaleLabel(since: lastDataAt)
                if status == .faulty { Text(cause ?? "Es kommen keine Zustände mehr an.").font(.caption).foregroundStyle(.secondary) }
            } else {
                Text("Stand: \(EventRules.timeText(state.timeUtc, seconds: true))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !state.timeValid {
                Label("Gerätezeit nicht gesetzt: Zeitangaben sind unzuverlässig.", systemImage: "clock.badge.exclamationmark")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .cardBackground(tint: connection == .live ? nil : tint)
        .accessibilityElement(children: .combine)
    }
}

/// Kleine Gerätedaten am Ende (WLAN, SD-Karte).
private struct DeviceFooter: View {
    let state: DeviceState

    var body: some View {
        AdaptiveStack(spacing: 16) {
            Label("\(state.device.wifiRssiDbm) dBm", systemImage: "wifi")
            Label(state.device.sdOk ? "SD ok" : "SD-Fehler", systemImage: state.device.sdOk ? "sdcard" : "exclamationmark.triangle.fill")
                .foregroundStyle(state.device.sdOk ? Color.secondary : Color.red)
            Label(state.device.ip, systemImage: "network")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .labelStyle(.titleAndIcon)
    }
}
