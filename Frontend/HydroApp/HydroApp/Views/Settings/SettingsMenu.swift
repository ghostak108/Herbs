import Foundation

/// Unterseiten der Einstellungen (N1, C63). Jede Seite hat eine eigene View-Datei in `Views/Settings/Pages/`.
nonisolated enum SettingsPage: String, CaseIterable, Identifiable, Hashable, Sendable {
    case device, herbs, notifications, limits, data, dosing, schedules, help, display

    var id: String { rawValue }

    /// Titel in der Hauptliste und in der Navigationsleiste der Unterseite.
    var title: String {
        switch self {
        case .device: "Dein Herbs"
        case .herbs: "Meine Kräuter"
        case .notifications: "Mitteilungen"
        case .limits: "Grenzen"
        case .data: "Daten und Grenzwerte"
        case .dosing: "Dosierung"
        case .schedules: "Zeitpläne"
        case .help: "Hilfe"
        case .display: "App und Datenschutz"
        }
    }

    /// Ein Satz unter dem Titel: was die Seite bewirkt. `nil`, wenn die Seite sich selbst erklärt.
    var intro: String? {
        switch self {
        case .device: "Name, Verbindung und Dünger."
        case .herbs: "Was gerade in deinem Turm wächst."
        case .notifications: "Warnungen kommen nur, solange Herbs geöffnet ist."
        case .limits: "Außerhalb davon meldet sich dein Herbs."
        case .data: "Außerhalb dieser Grenzen löst das Gerät eine Warnung aus."
        case .dosing: "So viel Dünger darf das Gerät höchstens geben."
        case .display: "Gilt nur für diese App."
        case .help: "Such ein Wort oder wähle einen Bereich."
        case .schedules: nil
        }
    }

    var symbol: String {
        switch self {
        case .device, .herbs: "leaf"
        case .notifications: "bell"
        case .limits: "slider.horizontal.3"
        case .data: "chart.line.uptrend.xyaxis"
        case .dosing: "eyedropper"
        case .schedules: "calendar.badge.clock"
        case .help: "questionmark.circle"
        case .display: "iphone"
        }
    }
}

/// Reiner Menüaufbau der Einstellungen: welche Zeilen es gibt, in welcher Reihenfolge und was rechts steht.
/// Ohne UI, damit Standard und Entwicklermodus klar getrennt und testbar bleiben.
nonisolated enum SettingsMenu {
    /// Zeilen unter der Gerätekarte; „Dein Herbs“ öffnet die Karte selbst. Ohne Geräteeinstellungen (`hasSettings == false`: erste
    /// Kopplung, Gerät nicht erreichbar) bleiben Kräuter (liegen nur auf dem iPhone), Hilfe und App. „Grenzen“ gibt es nur im Standardmodus (Entscheidung 70), der
    /// Entwicklermodus hat dafür Zahlenfelder unter „Daten und Grenzwerte“.
    static func items(mode: AppMode, hasSettings: Bool) -> [SettingsPage] {
        guard hasSettings else { return [.herbs, .help, .display] }
        return [.herbs, .notifications] + (mode == .developer ? [.data, .dosing, .schedules] : [.limits]) + [.help, .display]
    }

    /// Messwerte mit Regler auf der Seite „Grenzen“. Säuregrad und Licht nur, wenn schon eine Grenze gespeichert ist: Sie muss
    /// abschaltbar bleiben, neue setzt man im Entwicklermodus. Wasser hat keinen Regler, sondern einen Schalter.
    static func limitMetrics(sensors: MetricMap<SensorStatus>?, stored: Set<Metric>) -> [Metric] {
        let always: [Metric] = [.waterTempC, .ecMsCm, .airTempC, .airHumidityPct]
        return (always + [.lux, .ph].filter(stored.contains)).filter { sensors?[$0] != .notInstalled }
    }

    /// Reihenfolge der Messwerte im Dashboard und in der Unterliste „Daten und Grenzwerte“. Sensoren, die das Gerät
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
        var notificationsOn = false
        var calibrated = false
        var scheduleRows = 0
        var herbs = 0
    }

    static func summary(_ page: SettingsPage, _ input: Summary) -> String {
        switch page {
        case .herbs: input.herbs == 0 ? "" : "\(input.herbs)"
        case .notifications: input.notificationsOn ? "an" : "aus"
        case .dosing: input.calibrated ? "kalibriert" : "nicht kalibriert"
        case .schedules: input.scheduleRows == 1 ? "1 Eintrag" : "\(input.scheduleRows) Einträge"
        // „Daten und Grenzwerte“ braucht die ganze Breite, sonst bricht es mitten im Wort um.
        case .device, .limits, .data, .help, .display: ""
        }
    }
}
