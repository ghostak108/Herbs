import Foundation

// Regel der automatischen Düngung (API.md Abschnitt 4 und 8, v1.2) als reine Funktion.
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
    var tankEmpty: Bool
    var pumpOn: Bool
    var calibrated: Bool
    /// Kritischer Alarm aktiv (auch Failsafe).
    var criticalAlarm: Bool
    /// Eine Dosierung läuft gerade.
    var jobRunning: Bool
    /// Ende der letzten Dosierung (jeder Art) und der letzten automatischen Dosis.
    var lastDoseEnd: Date?
    var lastAutoDoseEnd: Date?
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
    /// Prüfreihenfolge: Sperren zuerst (Sicherheit vor Regelung), dann laufende Dosis, Mischzeit, Regelabweichung.
    static func evaluate(_ i: AutoDosingInput) -> AutoDosingDecision {
        func blocked(_ reason: AutoDosingBlockReason) -> AutoDosingDecision {
            .init(state: .blocked, reason: reason, nextCheck: nil, doseMl: nil)
        }
        let s = i.settings
        guard s.enabled, s.isComplete,
              let target = s.targetEcMsCm, let band = s.bandMsCm, let dose = s.doseMl,
              let mixWait = s.mixWaitS, let perHour = s.maxDosesPerHour, let perDay = s.maxMlPerDay
        else { return .init(state: .off, reason: nil, nextCheck: nil, doseMl: nil) }

        if i.ecStatus == .error || i.ecStatus == .missing || (i.phStatus == .error && hasGuard(i.phGuard)) { return blocked(.sensorError) }
        if i.ecStatus == .stale || (i.phStatus == .stale && hasGuard(i.phGuard)) { return blocked(.staleValue) }
        guard let ec = i.ec, ec.isFinite, ec >= 0, i.ecStatus == .ok else { return blocked(.outOfRange) }
        if hasGuard(i.phGuard), i.phStatus == .ok {
            guard let ph = i.ph, ph.isFinite else { return blocked(.outOfRange) }
            if let min = i.phGuard?.min, ph < min { return blocked(.phOutOfRange) }
            if let max = i.phGuard?.max, ph > max { return blocked(.phOutOfRange) }
        }
        if i.criticalAlarm { return blocked(.alarmActive) }
        if i.tankEmpty { return blocked(.tankEmpty) }
        if i.dosing.requireCirculation && !i.pumpOn { return blocked(.pumpOff) }
        if !i.calibrated { return blocked(.notCalibrated) }

        if i.jobRunning { return .init(state: .dosing, reason: nil, nextCheck: nil, doseMl: nil) }

        if let last = i.lastAutoDoseEnd {
            let ready = last.addingTimeInterval(Double(mixWait))
            if i.now < ready { return .init(state: .waitingMix, reason: nil, nextCheck: ready, doseMl: nil) }
        }
        guard ec < target - band else { return .init(state: .idle, reason: nil, nextCheck: nil, doseMl: nil) }

        // Die Regelung will düngen: die Grenzen der Firmware gelten zusätzlich und zuletzt.
        let amount = min(dose, i.dosing.maxSingleMl, i.hardLimits.maxSingleMl)
        let hourCap = min(i.dosing.maxPerHourMl, i.hardLimits.maxPerHourMl)
        if i.dosesLastHour >= perHour || i.dosedLastHourMl + amount > hourCap + 1e-9 { return blocked(.rateLimit) }
        if let last = i.lastDoseEnd, i.now.timeIntervalSince(last) < Double(i.dosing.minIntervalS) { return blocked(.rateLimit) }
        if i.dosedTodayMl + amount > perDay + 1e-9 { return blocked(.dailyLimit) }
        return .init(state: .dosing, reason: nil, nextCheck: nil, doseMl: amount)
    }

    private static func hasGuard(_ g: PhGuard?) -> Bool { g?.min != nil || g?.max != nil }
}
