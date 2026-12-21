import Foundation

/// Unterseiten der Einstellungen (N1). Jede Seite hat eine eigene View-Datei in `Views/Settings/Pages/`.
nonisolated enum SettingsPage: String, CaseIterable, Identifiable, Hashable, Sendable {
    case connection, device, fertilizer, notifications, data, dosing, schedules, display

    var id: String { rawValue }

    /// Titel in der Hauptliste und in der Navigationsleiste der Unterseite.
    var title: String {
        switch self {
        case .connection: "Verbindung"
        case .device: "Dein Herbs"
        case .fertilizer: "Dünger"
        case .notifications: "Benachrichtigen"
        case .data: "Daten und Grenzwerte"
        case .dosing: "Dosierung"
        case .schedules: "Zeitpläne"
        case .display: "Ansicht"
        }
    }

    var symbol: String {
        switch self {
        case .connection: "wifi"
        case .device: "leaf"
        case .fertilizer: "drop"
        case .notifications: "bell"
        case .data: "chart.line.uptrend.xyaxis"
        case .dosing: "eyedropper"
        case .schedules: "calendar.badge.clock"
        case .display: "eye"
        }
    }
}

/// Reiner Menüaufbau der Einstellungen: welche Zeilen es gibt, in welcher Reihenfolge und was rechts steht.
/// Ohne UI, damit Standard und Entwicklermodus klar getrennt und testbar bleiben.
nonisolated enum SettingsMenu {
    /// Zeilen der Hauptliste. Ohne Geräteeinstellungen (`hasSettings == false`: erste Kopplung, Gerät nicht erreichbar)
    /// bleiben nur Verbindung und Ansicht, wie bisher. „Dünger“ erscheint nur bei Geräten mit bekannter Quelle (v1.3).
    /// Technik (Daten und Grenzwerte, Dosierung, Zeitpläne) gibt es nur im Entwicklermodus.
    static func items(mode: AppMode, hasSettings: Bool, hasFertilizer: Bool) -> [SettingsPage] {
        guard hasSettings else { return [.connection, .display] }
        var pages: [SettingsPage] = [.connection, .device]
        if hasFertilizer { pages.append(.fertilizer) }
        pages.append(.notifications)
        if mode == .developer { pages += [.data, .dosing, .schedules] }
        pages.append(.display)
        return pages
    }

    /// Messwerte der Unterliste „Daten und Grenzwerte“ in der Reihenfolge des Dashboards. Sensoren, die das Gerät
    /// als nicht verbaut meldet, erscheinen nicht. Ohne Statusangabe (`nil`) bleiben alle sichtbar.
    static let metricOrder: [Metric] = [.waterTempC, .ecMsCm, .ph, .levelPct, .airTempC, .airHumidityPct, .lux]

    static func dataMetrics(sensors: MetricMap<SensorStatus>?) -> [Metric] {
        metricOrder.filter { sensors?[$0] != .notInstalled }
    }

    /// Kurzfassung der Grenzen eines Messwerts für die Unterliste („12 bis 28“, „ab 12“, „bis 28“, „keine Grenze“).
    static func limitsSummary(_ threshold: Threshold) -> String {
        switch (threshold.min, threshold.max) {
        case let (low?, high?): "\(SettingsRules.number(low)) bis \(SettingsRules.number(high))"
        case let (low?, nil): "ab \(SettingsRules.number(low))"
        case let (nil, high?): "bis \(SettingsRules.number(high))"
        case (nil, nil): "keine Grenze"
        }
    }

    /// Eingabe für die Kurzfassung rechts in der Zeile (nur Werte, keine Views).
    struct Summary: Equatable {
        var connection = ""
        var deviceName = ""
        var fertilizerName: String?
        var notificationsOn = false
        var metricCount = 0
        var calibrated = false
        var scheduleRows = 0
        var developer = false
    }

    static func summary(_ page: SettingsPage, _ input: Summary) -> String {
        switch page {
        case .connection: input.connection
        case .device: input.deviceName
        case .fertilizer: input.fertilizerName ?? ""
        case .notifications: input.notificationsOn ? "an" : "aus"
        case .data: input.metricCount == 1 ? "1 Messwert" : "\(input.metricCount) Messwerte"
        case .dosing: input.calibrated ? "kalibriert" : "nicht kalibriert"
        case .schedules: input.scheduleRows == 1 ? "1 Eintrag" : "\(input.scheduleRows) Einträge"
        case .display: input.developer ? "Entwicklermodus" : "Standard"
        }
    }
}
