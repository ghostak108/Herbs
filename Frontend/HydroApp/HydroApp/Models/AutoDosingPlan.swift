import Foundation

// Regel der automatischen Düngung (API.md Abschnitte 1, 4, 6 und 8, v1.5) als reine Funktion.
// Die echte Regelung läuft in der Firmware; dies ist ihre ausführbare Referenz (wie `CirculationPlan`)
// und wird vom Mock benutzt. Keine Zahl hier ist festgelegt: alle Parameter kommen aus `AutoDosingSettings`.

nonisolated struct AutoDosingInput: Sendable {
    var now: Date
    var settings: AutoDosingSettings
    var phGuard: PhGuard?
    var dosing: DosingSettings
    var hardLimits: HardLimits
    var ec: Double?
    var ecStatus: SensorStatus
    var ph: Double?
    var phStatus: SensorStatus
    /// Füllstand 0 bei gültigem Sensor. Alles Unklare steht in `levelStatus` und sperrt als Sensorfehler.
    var tankEmpty: Bool
    var levelStatus: SensorStatus = .ok
    /// Pumpe läuft gerade. Nur für das Ende der Mischzeit: Stillstand im Zyklus ist keine Sperre.
    var pumpOn: Bool
    /// Pumpe von Hand pausiert (`mode: off`).
    var pumpPausedByHand: Bool
    /// WLAN länger als 10 min weg.
    var wifiLost: Bool = false
    var calibrated: Bool
    /// Kritischer Alarm außer `level_empty` und `sensor_error:level_pct`, also vor allem Failsafe (Uhrzeit ungültig).
    var criticalAlarm: Bool
    /// Eine Dosierung läuft gerade.
    var jobRunning: Bool
    /// Ende der letzten Dosis jeder Art (Mindestabstand).
    var lastDoseEnd: Date?
    /// Pumpenlaufzeit in Sekunden seit der letzten Dosis **jeder** Art, bei stehender Pumpe angehalten. `nil`: noch keine Dosis.
    var mixedS: Double?
    /// EC wurde nach dem Ende der Mischzeit neu gemessen. EC wird nur bei stehender Pumpe gemessen; ohne diese Prüfung
    /// würde direkt nach der Mischzeit der alte, niedrige Wert eine zweite Dosis auslösen.
    var ecMeasuredAfterMix: Bool = true
    var dosesLastHour: Int
    var dosedLastHourMl: Double
    var dosedTodayMl: Double
}

nonisolated struct AutoDosingDecision: Sendable, Equatable {
    var state: AutoDosingPhase
    var reason: AutoDosingBlockReason?
    var nextCheck: Date?
    /// Menge der Dosis, die jetzt zu starten ist (nur bei `.dosing`).
    var doseMl: Double?
}

nonisolated enum AutoDosingPlan {
    /// Darunter gilt die EC-Sonde als abgezogen oder trocken. **Platzhalter, gerechnet, nicht gemessen:** Der ADC des ESP32
    /// ist erst ab 150 mV spezifiziert, das sind ca. 0,12 mS/cm. Endgültig erst nach Messung mit Leitungswasser.
    static let ecFloorMsCm = 0.12
    /// Ab hier endet der Messbereich (Entscheidung 48): Status `out_of_range`.
    static let ecCeilingMsCm = 2.0
    /// Kleinste Dosis (API.md Abschnitt 6, Prüfung 1).
    static let minDoseMl = 0.1

    /// Prüfreihenfolge: Sperren zuerst (Sicherheit vor Regelung), dann laufende Dosis, Mischzeit, Regelabweichung.
    static func evaluate(_ i: AutoDosingInput) -> AutoDosingDecision {
        func blocked(_ reason: AutoDosingBlockReason) -> AutoDosingDecision {
            .init(state: .blocked, reason: reason, nextCheck: nil, doseMl: nil)
        }
        let s = i.settings
        guard s.enabled, s.isComplete,
              let target = s.targetEcMsCm, let band = s.bandMsCm, let dose = s.doseMl,
              let mixWait = s.mixWaitS, let perHour = s.maxDosesPerHour, let perDay = s.maxMlPerDay,
              dose >= minDoseMl // kleiner wäre keine ausführbare Portion
        else { return .init(state: .off, reason: nil, nextCheck: nil, doseMl: nil) }

        // Mit gesetzter pH-Grenze zählt nur `ok`; allein `not_installed` hebt die Sperre auf.
        let needsPh = hasGuard(i.phGuard) && i.phStatus != .notInstalled
        if i.levelStatus != .ok { return blocked(.sensorError) }
        if [.error, .missing, .unknown].contains(i.ecStatus) { return blocked(.sensorError) }
        if needsPh, [.error, .missing, .unknown].contains(i.phStatus) { return blocked(.sensorError) }
        if i.ecStatus == .stale || (needsPh && i.phStatus == .stale) { return blocked(.staleValue) }
        guard let ec = i.ec, ec.isFinite, ec >= 0, i.ecStatus == .ok else { return blocked(.outOfRange) }
        if ec < ecFloorMsCm { return blocked(.sensorError) }
        if ec >= ecCeilingMsCm { return blocked(.outOfRange) }
        if needsPh {
            guard i.phStatus == .ok else { return blocked(.outOfRange) }
            guard let ph = i.ph, ph.isFinite else { return blocked(.outOfRange) }
            if let min = i.phGuard?.min, ph < min { return blocked(.phOutOfRange) }
            if let max = i.phGuard?.max, ph > max { return blocked(.phOutOfRange) }
        }
        if i.tankEmpty { return blocked(.tankEmpty) }
        if i.criticalAlarm { return blocked(.alarmActive) }
        // Die Pause eines Zyklus sperrt nicht: Die Dosis schaltet die Pumpe selbst ein.
        if i.dosing.requireCirculation && i.pumpPausedByHand { return blocked(.pumpOff) }
        if i.wifiLost { return blocked(.wifiLost) }
        if !i.calibrated { return blocked(.notCalibrated) }

        if i.jobRunning { return .init(state: .dosing, reason: nil, nextCheck: nil, doseMl: nil) }

        if let mixed = i.mixedS {
            let rest = Double(mixWait) - mixed
            // Steht die Pumpe, ist das Ende der Mischzeit nicht vorhersagbar.
            if rest > 0 {
                return .init(state: .waitingMix, reason: nil, nextCheck: i.pumpOn ? i.now.addingTimeInterval(rest) : nil, doseMl: nil)
            }
            if !i.ecMeasuredAfterMix { return .init(state: .waitingMix, reason: nil, nextCheck: nil, doseMl: nil) }
        }
        guard ec < target - band else { return .init(state: .idle, reason: nil, nextCheck: nil, doseMl: nil) }

        // Die Regelung will düngen: die Grenzen der Firmware gelten zusätzlich und zuletzt.
        let amount = min(dose, i.dosing.maxSingleMl, i.hardLimits.maxSingleMl)
        let hourCap = min(i.dosing.maxPerHourMl, i.hardLimits.maxPerHourMl)
        if i.dosesLastHour >= perHour || i.dosedLastHourMl + amount > hourCap + 1e-9 { return blocked(.rateLimit) }
        if let last = i.lastDoseEnd, i.now.timeIntervalSince(last) < Double(i.dosing.minIntervalS) { return blocked(.rateLimit) }
        if i.dosedTodayMl + amount > min(perDay, i.hardLimits.maxPerDayMl ?? .infinity) + 1e-9 { return blocked(.dailyLimit) }
        return .init(state: .dosing, reason: nil, nextCheck: nil, doseMl: amount)
    }

    private static func hasGuard(_ g: PhGuard?) -> Bool { g?.min != nil || g?.max != nil }
}
