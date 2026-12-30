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

    // MARK: Düngeautomatik (C67)

    /// `nil`: Das Gerät kennt die Automatik nicht (`API.md` Abschnitt 4), dann gibt es keine Karte.
    /// Der Schalter steht in den Einstellungen, was wirklich geschieht im Zustand: Eine laufende Gabe geht deshalb vor „Aus“.
    static func autoLine(_ state: AutoDosingState?, settings: DeviceSettings?, data: DataStatus, receivedAt: Date?, now: Date, timeZone: TimeZone) -> CareLine? {
        guard settings.map({ $0.autoDosing != nil }) ?? (state != nil) else { return nil }
        let line = currentAutoLine(state, auto: settings?.autoDosing, now: now, timeZone: timeZone)
        var shown = CareRules.asOf(line, data: data, detail: HomeRules.staleText(since: receivedAt, now: now))
        // `asOf` behält den Grund nur bei Warnungen. WLAN, Stundenlimit und Tagesmenge sind keine, ihr Grund soll trotzdem stehen bleiben.
        if line.word == blockedWord { shown.rest = line.rest }
        return shown
    }

    private static func currentAutoLine(_ state: AutoDosingState?, auto: AutoDosingSettings?, now: Date, timeZone: TimeZone) -> CareLine {
        if state?.state == .dosing { return CareLine(.good, "Dosiert", "automatische Gabe läuft") }
        if let auto, !auto.enabled { return offLine }
        if let auto, !auto.isComplete { return CareLine(.notice, "Nicht eingerichtet", "Zielwerte fehlen") }
        switch state?.state {
        case .off where auto == nil: return offLine
        case nil, .off: return CareLine(.unknown, "Eingeschaltet", "Gerät meldet noch nichts")
        case .idle: return CareLine(.good, "Bereit", "EC im Zielbereich")
        case .waitingMix:
            return CareLine(.good, "Mischzeit", state?.nextCheckUtc.map { "Messung \(CareRules.whenText($0, now: now, timeZone: timeZone))" } ?? "danach misst das Gerät neu")
        case .dosing: return CareLine(.good, "Dosiert", "automatische Gabe läuft")
        case .blocked: return blockedLine(state?.reason ?? .unknown)
        case .unknown: return CareLine(.unknown, "Unbekannt", "Gerät meldet etwas Neues")
        }
    }

    private static let offLine = CareLine(.unknown, "Aus", "EC-Regelung ausgeschaltet")
    private static let blockedWord = "Gesperrt"

    /// Ohne `default`: Kommt ein Sperrgrund dazu, scheitert der Build, bis er einen Satz hat.
    private static func blockedLine(_ reason: AutoDosingBlockReason) -> CareLine {
        let because = switch reason {
        case .sensorError: "Fehler an EC, pH oder Füllstand"
        case .staleValue: "Messwert veraltet"
        case .outOfRange: "Messwert fehlt oder unplausibel"
        case .phOutOfRange: "pH außerhalb der Grenzen"
        case .alarmActive: "kritischer Alarm aktiv"
        case .tankEmpty: "Tank leer"
        case .pumpOff: "Tauchpumpe von Hand pausiert"
        case .wifiLost: "WLAN länger als 10 Minuten weg"
        case .notCalibrated: "Düngerpumpe nicht kalibriert"
        case .rateLimit: "Stundenlimit oder Mindestabstand"
        case .dailyLimit: "Tagesmenge erreicht"
        case .unknown: "Grund unbekannt"
        }
        return CareLine(AutoDosingRules.blocked(reason).level, blockedWord, because)
    }

    /// Wohin ein Tipp auf den Schalter führen kann: Die Karte hält für den längsten Satz Platz frei.
    static let reservedAuto = [offLine] + AutoDosingBlockReason.allCases.map(blockedLine)

    /// „Heute“ nur mit frischem Stand: Der alte kann von gestern sein.
    static func autoNote(_ state: AutoDosingState?, data: DataStatus, timeZone: TimeZone) -> String {
        guard let state else { return "Das Gerät meldet noch keine Tagesmenge." }
        let amount = ControlRules.number(state.dosedTodayMl)
        guard data == .current else { return "Zuletzt gemeldete Tagesmenge: \(amount) ml, alle Gaben zusammen." }
        let last = state.lastDoseUtc.map { date in
            let p = CirculationPlan.calendar(timeZone).dateComponents([.hour, .minute], from: date)
            return String(format: "Letzte automatische Gabe um %d:%02d Uhr.", p.hour ?? 0, p.minute ?? 0)
        }
        return "Heute \(amount) ml, alle Gaben zusammen. " + (last ?? "Noch keine automatische Gabe.")
    }

    /// Wie in der Pflege: gesperrt mit altem Stand, ohne Einstellungen und solange ein Befehl läuft.
    static func autoSwitchLocked(_ settings: DeviceSettings?, data: DataStatus, isSending: Bool) -> Bool {
        isSending || settings?.autoDosing == nil || !data.allowsSwitching
    }
}
