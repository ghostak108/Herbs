import Foundation

// Klartext für die automatische Düngung (`AutoDosingState`, API v1.2): reine Logik ohne UI, damit sie ohne
// Simulator prüfbar bleibt. Die Oberfläche (Pflege-Tab) kommt in Schritt 13b. Keine Zahlen aus der Regelung
// im Text: Ziel und Grenzen sind noch nicht festgelegt, der Text bleibt deshalb allgemein.

nonisolated struct AutoDosingText: Sendable, Equatable {
    var title: String
    var detail: String?
    var symbol: String
    var level: HomeLevel
}

nonisolated enum AutoDosingRules {
    /// Hauptaussage der Düngen-Karte. `nil`, wenn das Gerät die Auto-Düngung nicht kennt (ältere Firmware).
    static func summary(_ state: AutoDosingState?, now: Date, timeZone: TimeZone) -> AutoDosingText? {
        guard let state else { return nil }
        switch state.state {
        case .off:
            return .init(title: "Automatisches Düngen ist aus", detail: "Du kannst es in der Pflege einschalten.",
                         symbol: "drop.degreesign.slash", level: .unknown)
        case .idle:
            return .init(title: "Nährstoffe passen", detail: "Es wird nur gedüngt, wenn es nötig ist.",
                         symbol: "checkmark.circle.fill", level: .good)
        case .waitingMix:
            let when = state.nextCheckUtc.map { "Die nächste Messung ist \(CareRules.whenText($0, now: now, timeZone: timeZone))." }
            return .init(title: "Wartet auf die Mischung", detail: when, symbol: "drop.halffull", level: .good)
        case .dosing:
            return .init(title: "Dünger wird gegeben", detail: nil, symbol: "drop.fill", level: .good)
        case .blocked:
            return blocked(state.reason)
        case .unknown:
            return .init(title: "Düngen: Zustand unbekannt", detail: "Das Gerät meldet etwas, das diese App noch nicht kennt.",
                         symbol: "questionmark.circle", level: .unknown)
        }
    }

    /// Karte im Start: nur wenn das Gerät das Düngen gerade sperrt (sonst bleibt der Start ruhig).
    static func blockedNotice(_ state: AutoDosingState?) -> AutoDosingText? {
        guard state?.state == .blocked else { return nil }
        return blocked(state?.reason)
    }

    /// „Düngen pausiert“ mit Grund und, wo es eine gibt, einer Handlung. Unbekannte Gründe: allgemeine Pause.
    static func blocked(_ reason: AutoDosingBlockReason?) -> AutoDosingText {
        let (because, hint, level): (String, String?, HomeLevel) = switch reason ?? .unknown {
        case .sensorError: ("ein Sensor einen Fehler meldet", "Prüfe Sensor und Kabel.", .action)
        case .staleValue: ("die Messwerte nicht mehr aktuell sind", "Das gibt sich meist von selbst. Prüfe sonst die Sensoren.", .notice)
        case .outOfRange: ("ein Messwert nicht stimmen kann", "Prüfe den Sensor.", .action)
        case .phOutOfRange: ("der Säuregrad nicht passt", "Prüfe den Säuregrad und gleiche ihn aus, bevor weiter gedüngt wird.", .action)
        case .alarmActive: ("gerade eine Warnung aktiv ist", "Löse zuerst die Warnung.", .action)
        case .tankEmpty: ("zu wenig Wasser im Tank ist", "Fülle Wasser nach.", .action)
        case .pumpOff: ("die Umwälzpumpe steht", "Dünger wird nur gegeben, wenn das Wasser läuft.", .notice)
        case .notCalibrated: ("die Düngerpumpe noch nicht eingemessen ist", "Miss die Pumpe in den Einstellungen ein.", .action)
        case .rateLimit: ("schon genug gedüngt wurde", "Das ist ein Schutz. Es geht automatisch weiter.", .notice)
        case .dailyLimit: ("die Tagesmenge erreicht ist", "Morgen geht es weiter.", .notice)
        case .unknown: ("das Gerät eine Pause eingelegt hat", nil, .notice)
        }
        return .init(title: "Düngen pausiert, weil \(because)", detail: hint, symbol: "pause.circle.fill", level: level)
    }

    /// „Zuletzt gedüngt: vor 12 Minuten“. `nil` ohne Dosis heute.
    static func lastDoseText(_ state: AutoDosingState?, now: Date, timeZone: TimeZone) -> String? {
        guard let last = state?.lastDoseUtc else { return nil }
        let seconds = now.timeIntervalSince(last).clampedInt
        if seconds < 60 { return "Zuletzt gedüngt: gerade eben" }
        if seconds < 90 * 60 { return "Zuletzt gedüngt: vor \(max(1, (seconds + 30) / 60)) Minuten" }
        let p = CirculationPlan.calendar(timeZone).dateComponents([.hour, .minute], from: last)
        return String(format: "Zuletzt gedüngt: heute um %d:%02d Uhr", p.hour ?? 0, p.minute ?? 0)
    }

    /// „Heute 3,5 ml“ (alle Dosierungen des Tages).
    static func todayText(_ state: AutoDosingState?) -> String? {
        guard let ml = state?.dosedTodayMl else { return nil }
        let number = ml == ml.rounded() ? String(ml.clampedInt) : String(format: "%.1f", ml).replacingOccurrences(of: ".", with: ",")
        return "Heute \(number) ml"
    }
}
