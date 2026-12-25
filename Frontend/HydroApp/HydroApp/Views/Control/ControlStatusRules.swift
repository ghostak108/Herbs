import Foundation

/// Ein Satz je Pumpe für die Steuerung (C63), aufgebaut wie in der Pflege (`CareLine`), aber mit Zahlen und Fachwörtern.
nonisolated enum ControlStatusRules {
    static func circulationLine(_ circulation: Circulation, data: DataStatus, receivedAt: Date?, now: Date) -> CareLine {
        CareRules.asOf(currentLine(circulation, receivedAt: receivedAt, now: now), data: data, detail: HomeRules.staleText(since: receivedAt, now: now))
    }

    private static func currentLine(_ circulation: Circulation, receivedAt: Date?, now: Date) -> CareLine {
        // Der Grund geht vor dem Modus: Er nennt die Regel, die gerade entscheidet.
        if circulation.reason == .dryRunProtection { return CareLine(.action, "Aus", "Trockenlaufschutz, Tank leer oder Wasserstand unklar") }
        if circulation.mode == .failsafe || circulation.reason == .failsafe {
            return CareLine(.action, "Notprogramm", "Uhrzeit fehlt, 15 min an, 75 min aus")
        }
        switch (circulation.on, circulation.mode) {
        case (true, .on): return CareLine(.good, "An", "bis du „Zeitplan“ wählst")
        case (true, .auto): return CareLine(.good, "An", circulation.reason == .dosing ? "zum Düngen" : "nach Zeitplan")
        case (false, .auto): return CareLine(.good, "Aus", "nach Zeitplan")
        case (false, .off):
            return CareLine(.notice, "Pausiert", CareRules.pauseRemaining(circulation, receivedAt: receivedAt, now: now).map { "noch etwa " + CareRules.pauseText($0) } ?? "endet von selbst")
        default: return CareLine(.unknown, circulation.on ? "An" : "Aus", "unbekannter Modus")
        }
    }

    /// Sätze, zwischen denen ein Tipp auf „Zeitplan“, „An“ oder „Aus“ wechselt: Die Karte hält für sie Platz frei.
    static let reservedCirculation = [CareLine(.good, "An", "bis du „Zeitplan“ wählst"), CareLine(.good, "Pausiert", "noch etwa 3 Stunden 59 Minuten")]

    static func dosingLine(_ dosing: Dosing, data: DataStatus) -> CareLine {
        let today = "heute \(ControlRules.number(dosing.dosedTodayMl)) ml"
        let line = switch dosing.state {
        case .running: CareLine(.good, "Läuft", today)
        case .blocked: CareLine(.notice, "Gesperrt", "Stundenmenge erreicht")
        case .idle where !dosing.calibrated: CareLine(.notice, "Nicht kalibriert", "zuerst einmessen")
        case .idle: CareLine(.unknown, "Bereit", today)
        case .unknown: CareLine(.unknown, "Unbekannt", today)
        }
        return CareRules.asOf(line, data: data, detail: today)
    }

    /// „Letzte Stunde 1 von 15 ml“
    static func hourText(_ dosing: Dosing, maxPerHourMl: Double?) -> String {
        "Letzte Stunde " + ControlRules.number(dosing.dosedLastHourMl) + (maxPerHourMl.map { " von " + ControlRules.number($0) } ?? "") + " ml."
    }
}
