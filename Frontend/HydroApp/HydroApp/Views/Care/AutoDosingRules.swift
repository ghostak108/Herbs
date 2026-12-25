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

    /// Eingeschaltet, aber ohne Zielwerte: Das Gerät meldet dann nur `off` und düngt nie. `nil` in allen anderen Fällen.
    static func setupNotice(_ settings: AutoDosingSettings?) -> AutoDosingText? {
        guard let settings, settings.enabled, !settings.isComplete else { return nil }
        return .init(title: "Automatisches Düngen ist noch nicht eingerichtet",
                     detail: "Die Zielwerte fehlen, deshalb düngt dein Herbs nicht. Einstellen lassen sie sich in der App noch nicht.",
                     symbol: "exclamationmark.circle.fill", level: .notice)
    }

    /// Erklärung unter dem ausgeschalteten Schalter. Ohne Zielwerte nicht versprechen, dass das Gerät düngt.
    static func purposeText(_ settings: AutoDosingSettings?) -> String {
        settings?.isComplete == true ? "Das Gerät düngt von selbst, wenn die Nährstoffe knapp werden."
            : "Noch nicht eingerichtet: Die Zielwerte fehlen."
    }

    // MARK: Karte „Düngen“ in der Pflege (C60)

    /// Ein Satz: Ampel, Wort, Rest. „Aus“ ist grau (eine Wahl, kein Fehler), Sperren stehen mit Grund und Handlung da.
    /// Milliliter nennt nur das Blatt dahinter (Einheiten nur im Entwicklermodus, C57).
    static func line(_ state: AutoDosingState?, settings: DeviceSettings?, calm: Bool, data: DataStatus, now: Date, timeZone: TimeZone) -> CareLine {
        guard let settings else { return CareLine(.unknown, "Noch nicht geladen") }
        // Ein Dosierplan düngt auch ohne die Automatik: Dann darf hier nicht „du düngst selbst“ stehen (C63).
        let plan = planLine(settings, now: now, timeZone: timeZone).map { CareRules.asOf($0, data: data) }
        guard let auto = settings.autoDosing else { return plan ?? CareLine(.unknown, "Nicht verfügbar", "dafür braucht dein Gerät ein Update") }
        guard auto.enabled else { return plan ?? CareLine(.unknown, "Aus", auto.isComplete ? "du düngst selbst" : "noch nicht eingerichtet") }
        if setupNotice(auto) != nil { return CareLine(.notice, "Nicht eingerichtet", "die Zielwerte fehlen") }
        return CareRules.asOf(currentLine(state, calm: calm, now: now, timeZone: timeZone), data: data)
    }

    /// Düngen nach festen Zeiten; `nil` ohne aktiven Eintrag.
    private static func planLine(_ settings: DeviceSettings, now: Date, timeZone: TimeZone) -> CareLine? {
        guard let next = CirculationPlan.nextDose(settings.schedules.dosing, after: now, timeZone: timeZone) else { return nil }
        return CareLine(.good, "Nach Zeitplan", "wieder \(CareRules.whenText(next, now: now, timeZone: timeZone))")
    }

    /// Hinweis im Blatt „Düngen“: Der Dosierplan läuft neben dem Schalter, egal wie der steht.
    static func planNote(_ settings: DeviceSettings?, now: Date, timeZone: TimeZone) -> String? {
        guard let settings, let next = CirculationPlan.nextDose(settings.schedules.dosing, after: now, timeZone: timeZone) else { return nil }
        let when = CareRules.whenText(next, now: now, timeZone: timeZone)
        return settings.autoDosing?.enabled == true ? "Dazu düngt dein Herbs nach Zeitplan, das nächste Mal \(when)."
            : "Dein Herbs düngt nach Zeitplan, das nächste Mal \(when)."
    }

    private static func currentLine(_ state: AutoDosingState?, calm: Bool, now: Date, timeZone: TimeZone) -> CareLine {
        switch state?.state {
        case nil, .off: CareLine(.unknown, "Eingeschaltet", "das Gerät meldet noch nichts")
        case .idle: idleLine(calm: calm)
        case .waitingMix: CareLine(.good, "Dünger verteilt sich", state?.nextCheckUtc.map { "nächste Messung \(CareRules.whenText($0, now: now, timeZone: timeZone))" })
        case .dosing: CareLine(.good, "Dünger wird gegeben")
        case .blocked where state?.reason == .pumpOff: pumpOffLine
        case .blocked: CareLine(blocked(state?.reason).level, blockedWord(state?.reason ?? .unknown), blocked(state?.reason).detail)
        case .unknown: CareLine(.unknown, "Unbekannt", "das Gerät meldet etwas Neues")
        }
    }

    private static func idleLine(calm: Bool) -> CareLine { CareLine(.good, "Nährstoffe passen", calm ? "du musst nichts tun" : "kein Dünger nötig") }
    /// Kurz, weil ein Tipp auf „Pause“ hierher führt: Ein zweizeiliger Satz schöbe die Karte darunter weg.
    private static let pumpOffLine = CareLine(.notice, "Wartet", "bis das Wasser wieder läuft")
    static let reservedLines = [idleLine(calm: true), pumpOffLine]

    /// Das farbige Wort einer Sperre; Grund und Handlung stehen dahinter.
    private static func blockedWord(_ reason: AutoDosingBlockReason) -> String {
        switch reason {
        case .sensorError: "Sensor gestört"
        case .staleValue: "Wartet auf neue Werte"
        case .outOfRange: "Wert nicht messbar"
        case .phOutOfRange: "Säuregrad passt nicht"
        case .alarmActive: "Warnung aktiv"
        case .tankEmpty: "Zu wenig Wasser"
        case .pumpOff: "Wartet auf die Pumpe"
        case .wifiLost: "Wartet auf das WLAN"
        case .notCalibrated: "Düngerpumpe einmessen"
        case .rateLimit: "Genug Dünger gegeben"
        case .dailyLimit: "Genug Dünger für heute"
        case .unknown: "Düngen macht Pause"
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
        case .outOfRange: ("ein Messwert fehlt oder nicht messbar ist", "Prüfe den Sensor. Ist zu viel Dünger im Wasser, ersetze einen Teil durch frisches Wasser.", .action)
        case .phOutOfRange: ("der Säuregrad nicht passt", "Prüfe den Säuregrad und gleiche ihn aus, bevor weiter gedüngt wird.", .action)
        case .alarmActive: ("gerade eine Warnung aktiv ist", "Löse zuerst die Warnung.", .action)
        case .tankEmpty: ("zu wenig Wasser im Tank ist", "Fülle Wasser nach.", .action)
        case .pumpOff: ("die Tauchpumpe steht", "Dünger wird nur gegeben, wenn das Wasser läuft.", .notice)
        case .wifiLost: ("das WLAN zu lange weg war", "Es geht von selbst weiter, sobald das WLAN zurück ist.", .settling)
        case .notCalibrated: ("die Düngerpumpe noch nicht eingemessen ist", "Das geht in den Einstellungen im Entwicklermodus unter „Dosierung“. Danach düngt dein Herbs von selbst.", .notice)
        case .rateLimit: ("in kurzer Zeit genug gedüngt wurde", "Das ist ein Schutz. Es geht automatisch weiter.", .settling)
        case .dailyLimit: ("die Tagesmenge erreicht ist", "Morgen geht es weiter.", .settling)
        case .unknown: ("das Gerät eine Pause eingelegt hat", nil, .notice)
        }
        return .init(title: "Düngen pausiert, weil \(because)", detail: hint, symbol: "pause.circle.fill", level: level)
    }

    /// Kurze Überschrift für die Bühne; der volle Satz steht in der Pflege.
    static func shortTitle(_ reason: AutoDosingBlockReason) -> String {
        switch reason {
        case .sensorError: "Düngen wartet: Sensor gestört"
        case .staleValue: "Düngen wartet auf neue Werte"
        case .outOfRange: "Düngen wartet: Wert nicht messbar"
        case .phOutOfRange: "Düngen wartet: Säuregrad passt nicht"
        case .alarmActive: "Düngen wartet: Warnung aktiv"
        case .tankEmpty: "Düngen wartet: zu wenig Wasser"
        case .pumpOff: "Düngen wartet auf die Pumpe"
        case .wifiLost: "Düngen wartet auf das WLAN"
        case .notCalibrated: "Düngerpumpe einmessen"
        case .rateLimit: "Genug Dünger gegeben"
        case .dailyLimit: "Genug Dünger für heute"
        case .unknown: "Düngen macht Pause"
        }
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
