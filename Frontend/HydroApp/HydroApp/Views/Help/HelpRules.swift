import Foundation

// Hilfe (C40): „Was tun, wenn …“ für jeden Alarm (API.md Abschnitt 4) und Sperrgrund (Abschnitte 4, 6, 7), dazu das
// Glossar. Reine Logik ohne UI, geprüft mit `run-help-tests.sh`. Zahlen nur aus dem Vertrag, sonst keine.
// Die Messwert-Hinweise kommen aus `HomeRules.wording`, damit Start, Meldungen und Hilfe dasselbe sagen.

/// Bereiche der Hilfe (C63). Jedes Thema liegt in genau einem, siehe `HelpTopic.area`.
nonisolated enum HelpArea: String, CaseIterable, Identifiable, Hashable, Sendable {
    case water, dosing, values, device

    var id: String { rawValue }

    var title: String {
        switch self {
        case .water: "Wasser und Pumpe"
        case .dosing: "Düngen"
        case .values: "Messwerte"
        case .device: "Verbindung und Gerät"
        }
    }

    /// Beispiele unter dem Titel.
    var detail: String {
        switch self {
        case .water: "Tank leer, Wasserstand, Pumpe steht"
        case .dosing: "Zu viel, zu wenig, Pause, einmessen"
        case .values: "Temperatur, Licht, Säuregrad, Sensoren"
        case .device: "Nicht erreichbar, WLAN, Notprogramm"
        }
    }

    var symbol: String {
        switch self {
        case .water: "drop"
        case .dosing: "leaf"
        case .values: "thermometer.medium"
        case .device: "wifi"
        }
    }

    var topics: [HelpTopic] { HelpTopic.allCases.filter { $0.area == self } }
}

/// Eine Hilfeseite. Die Reihenfolge ist die Reihenfolge der Liste.
nonisolated enum HelpTopic: String, CaseIterable, Identifiable, Hashable, Sendable {
    case offline, tankEmpty, waterLevel, levelSensor, failsafe, timeNotSet
    case nutrients, acidity, waterTemp, airTemp, airHumidity, light, airPressure, sensorError, sdCard
    case doseLimit, doseTooSoon, doseBusy, doseAborted, notCalibrated, pumpOff, staleValues, outOfRange, alarmActive, wifiLost
    case unknownPause, unknownWarning

    var id: String { rawValue }

    // MARK: Zuordnung

    /// Ohne `default`, damit ein neues Thema ohne Bereich nicht baut.
    var area: HelpArea {
        switch self {
        case .tankEmpty, .waterLevel, .levelSensor, .pumpOff: .water
        case .nutrients, .doseLimit, .doseTooSoon, .doseBusy, .doseAborted, .notCalibrated, .staleValues, .outOfRange, .alarmActive, .unknownPause: .dosing
        case .acidity, .waterTemp, .airTemp, .airHumidity, .light, .airPressure, .sensorError: .values
        case .offline, .failsafe, .timeNotSet, .sdCard, .wifiLost, .unknownWarning: .device
        }
    }

    static func forAlarm(_ code: String) -> HelpTopic {
        switch code {
        case "level_empty": return .tankEmpty
        case "failsafe_active": return .failsafe
        case "time_not_set": return .timeNotSet
        case "sd_error": return .sdCard
        case "dosing_limit_reached": return .doseLimit
        case "sensor_error:level_pct": return .levelSensor
        default: break
        }
        if code.hasPrefix("sensor_error:") { return .sensorError }
        switch AlarmText.metric(of: code) {
        case .ecMsCm: return .nutrients
        case .ph: return .acidity
        case .waterTempC: return .waterTemp
        case .airTempC: return .airTemp
        case .airHumidityPct: return .airHumidity
        case .lux: return .light
        case .airPressureHpa: return .airPressure
        case .levelPct, .waterLevelPct: return .waterLevel
        case nil: return .unknownWarning
        }
    }

    /// Sperre der automatischen Düngung. Ohne `default`, damit ein neuer Grund ohne Hilfetext nicht baut.
    static func forBlock(_ reason: AutoDosingBlockReason) -> HelpTopic {
        switch reason {
        case .sensorError: .sensorError
        case .staleValue: .staleValues
        case .outOfRange: .outOfRange
        case .phOutOfRange: .acidity
        case .alarmActive: .alarmActive
        case .tankEmpty: .tankEmpty
        case .pumpOff: .pumpOff
        case .wifiLost: .wifiLost
        case .notCalibrated: .notCalibrated
        case .rateLimit, .dailyLimit: .doseLimit
        case .unknown: .unknownPause
        }
    }

    /// Abgelehnter Steuerbefehl (HTTP 409). `nil` = kein Sperrgrund.
    static func forCommand(_ code: String) -> HelpTopic? {
        switch code {
        case "dosing_busy": .doseBusy
        case "dosing_too_soon": .doseTooSoon
        case "dosing_limit_reached": .doseLimit
        case "not_calibrated": .notCalibrated
        case "circulation_off": .pumpOff
        case "dry_run_protection": .tankEmpty
        default: nil
        }
    }

    /// Hilfe zu einer Meldung; `nil` = es ist nichts zu tun, die Zeile bekommt keinen Link.
    static func forEvent(_ event: DeviceEvent) -> HelpTopic? {
        let d = event.data
        switch event.type {
        case "alarm_raised":
            return forAlarm(d["code"]?.string ?? "")
        case "auto_dosing_blocked":
            return forBlock(d["reason"]?.string.flatMap(AutoDosingBlockReason.init(rawValue:)) ?? .unknown)
        case "failsafe_entered":
            return .failsafe
        case "dosing_finished", "auto_dose_finished":
            guard d["aborted"]?.bool ?? false else { return nil }
            return forAbort(d["reason"]?.string)
        default:
            return nil
        }
    }

    /// Warum eine Gabe abbrach (API.md Abschnitt 7). Selbst gestoppt braucht keine Hilfe.
    static func forAbort(_ reason: String?) -> HelpTopic? {
        switch reason {
        case "user": nil
        case "tank_empty": .tankEmpty
        case "sensor_error": .levelSensor
        case "circulation_off": .pumpOff
        case "time_not_set": .timeNotSet
        case "wifi_lost": .wifiLost
        case "rate_limit", "daily_limit": .doseLimit
        case "not_calibrated": .notCalibrated
        default: .doseAborted
        }
    }

    // MARK: Texte

    var title: String {
        switch self {
        case .offline: "Die App erreicht dein Herbs nicht"
        case .tankEmpty: "Zu wenig Wasser im Tank"
        case .waterLevel: "Der Wasserstand passt nicht"
        case .levelSensor: "Der Wasserstand ist unklar"
        case .failsafe: "Das Gerät läuft im Notprogramm"
        case .timeNotSet: "Die Uhrzeit fehlt"
        case .nutrients: "Zu wenig oder zu viel Dünger"
        case .acidity: "Der Säuregrad (pH) passt nicht"
        case .waterTemp: "Das Wasser ist zu warm oder zu kalt"
        case .airTemp: "Es ist zu warm oder zu kalt um den Turm"
        case .airHumidity: "Die Luft ist zu trocken oder zu feucht"
        case .light: "Zu wenig oder zu viel Licht"
        case .airPressure: "Der Luftdruck liegt außerhalb"
        case .sensorError: "Ein Sensor misst nicht"
        case .sdCard: "Die Speicherkarte hat ein Problem"
        case .doseLimit: "Es wurde genug gedüngt"
        case .doseTooSoon: "Gerade wurde erst gedüngt"
        case .doseBusy: "Es wird schon Dünger gegeben"
        case .doseAborted: "Eine Düngergabe wurde abgebrochen"
        case .notCalibrated: "Die Düngerpumpe ist nicht eingemessen"
        case .pumpOff: "Die Tauchpumpe steht"
        case .staleValues: "Die Messwerte sind veraltet"
        case .outOfRange: "Ein Messwert fehlt oder ist nicht messbar"
        case .alarmActive: "Eine Warnung verhindert das Düngen"
        case .wifiLost: "Das WLAN war zu lange weg"
        case .unknownPause: "Das Gerät macht eine Pause beim Düngen"
        case .unknownWarning: "Eine unbekannte Warnung"
        }
    }

    var meaning: String {
        switch self {
        case .offline:
            "Die App bekommt keine Werte. Dein Herbs regelt selbst weiter, auch ohne App."
        case .tankEmpty:
            "Im Tank ist nicht genug Wasser. Zum Schutz bleiben die Pumpen aus und es wird nicht gedüngt."
        case .waterLevel:
            "Der gemessene Wasserstand liegt außerhalb des eingestellten Bereichs."
        case .levelSensor:
            "Der Sensor für den Wasserstand meldet einen Fehler. Zum Schutz bleiben die Pumpen aus."
        case .failsafe:
            CareRules.failsafeDetail + " Gedüngt wird in dieser Zeit nicht automatisch."
        case .timeNotSet:
            "Ohne Uhrzeit laufen die Zeitpläne nicht richtig."
        case .nutrients:
            "Der Nährstoffgehalt im Wasser liegt außerhalb des eingestellten Bereichs."
        case .acidity:
            "Bei einem unpassenden Säuregrad nehmen die Kräuter Nährstoffe schlechter auf. Es wird nicht automatisch gedüngt."
        case .waterTemp:
            "Die Wassertemperatur liegt außerhalb des eingestellten Bereichs."
        case .airTemp:
            "Die Lufttemperatur liegt außerhalb des eingestellten Bereichs."
        case .airHumidity:
            "Die Luftfeuchte liegt außerhalb des eingestellten Bereichs."
        case .light:
            "Die Helligkeit liegt außerhalb des eingestellten Bereichs."
        case .airPressure:
            "Der Luftdruck liegt außerhalb des eingestellten Bereichs. Das hängt vom Wetter ab."
        case .sensorError:
            "Das Gerät bekommt von einem Sensor keine brauchbaren Werte."
        case .sdCard:
            "Das Gerät läuft weiter, der Verlauf wird aber vielleicht nicht gespeichert."
        case .doseLimit:
            "Die Grenze für kurze Zeit oder für den Tag ist erreicht. Das schützt die Kräuter vor zu viel Dünger."
        case .doseTooSoon:
            "Zwischen zwei Gaben liegt eine Wartezeit, damit sich der Dünger im Wasser verteilt."
        case .doseBusy:
            "Es läuft immer nur eine Gabe zur selben Zeit."
        case .doseAborted:
            "Das Gerät hat eine Gabe vor dem Ende beendet. Es wurde weniger Dünger gegeben als geplant."
        case .notCalibrated:
            "Das Gerät weiß noch nicht, wie viel die Düngerpumpe fördert. Deshalb dosiert es nicht."
        case .pumpOff:
            "Dünger wird nur gegeben, wenn das Wasser läuft und ihn verteilt."
        case .staleValues:
            "Die letzte Messung ist zu alt, um danach zu düngen."
        case .outOfRange:
            "Ohne glaubhaften Messwert düngt das Gerät nicht."
        case .alarmActive:
            "Solange eine dringende Warnung besteht, wird nicht automatisch gedüngt."
        case .wifiLost:
            "Nach längerer Zeit ohne WLAN düngt das Gerät zur Sicherheit nicht mehr."
        case .unknownPause:
            "Das Gerät nennt einen Grund, den diese App noch nicht kennt."
        case .unknownWarning:
            "Das Gerät meldet etwas, das diese App noch nicht kennt."
        }
    }

    /// Schritte in der Reihenfolge, in der man sie versucht. Der Entwicklermodus hat andere Tabs, deshalb hängt der Weg vom Modus ab.
    func steps(developer: Bool) -> [String] {
        let messages = developer ? "„Ereignisse“" : "„Meldungen“"
        return switch self {
        case .offline:
            ["Ist das Gerät eingeschaltet?", "Ist die App im selben WLAN wie dein Herbs? Das Gerät braucht ein 2,4-GHz-Netz.",
             "Darf die App in den Systemeinstellungen auf das lokale Netzwerk zugreifen?",
             "Hilft das nicht: Gerät kurz vom Strom nehmen und in den Einstellungen unter „Dein Herbs“ die Einrichtung wiederholen."]
        case .tankEmpty:
            ["Fülle Wasser nach.", "Bleibt die Warnung trotz vollem Tank: Prüfe, ob der Schwimmer frei beweglich ist und das Kabel fest sitzt."]
        case .waterLevel:
            ["Schau in den Tank und fülle bei Bedarf Wasser nach.", "Passt der Stand, prüfe den Sensor und die eingestellte Grenze."]
        case .levelSensor:
            ["Prüfe, ob das Kabel des Schwimmers fest sitzt und der Schwimmer frei beweglich ist.",
             "Bleibt der Fehler, starte das Gerät neu."]
        case .failsafe, .timeNotSet:
            ["Stelle sicher, dass dein WLAN läuft und das Gerät es erreicht. Darüber holt es die Uhrzeit.",
             "Starte das Gerät neu, wenn die Warnung bleibt."]
        case .nutrients:
            ["Zu wenig: " + Self.hint(.ecMsCm, low: true), "Zu viel: " + Self.hint(.ecMsCm, low: false),
             "Ist „Automatisch düngen“ eingeschaltet, gib nicht zusätzlich von Hand Dünger dazu."]
        case .acidity:
            [Self.hint(.ph, low: true), "Ändere in kleinen Schritten und miss danach erneut."]
        case .waterTemp:
            ["Zu kalt: " + Self.hint(.waterTempC, low: true), "Zu warm: " + Self.hint(.waterTempC, low: false)]
        case .airTemp:
            ["Zu kalt: Stelle den Turm an einen wärmeren Ort.", "Zu warm: Stelle den Turm kühler oder schattiger auf."]
        case .airHumidity:
            ["Zu trocken: Lüfte nicht zu stark oder stelle den Turm geschützter auf.", "Zu feucht: Lüfte den Raum."]
        case .light:
            ["Zu dunkel: " + Self.hint(.lux, low: true), "Zu hell: " + Self.hint(.lux, low: false)]
        case .airPressure:
            ["Du musst nichts tun."]
        case .sensorError:
            ["Prüfe, ob der Sensor richtig steckt und das Kabel unbeschädigt ist.", "Starte das Gerät neu.",
             "Kommt der Fehler wieder, kann der Sensor defekt sein."]
        case .sdCard:
            ["Trenne das Gerät vom Strom.", "Stecke die Speicherkarte neu ein und starte wieder.",
             "Bleibt die Warnung, ist die Karte vermutlich defekt."]
        case .doseLimit:
            ["Warte ab, es geht von selbst weiter.", "Gib nicht zusätzlich von Hand Dünger dazu."]
        case .doseTooSoon:
            ["Warte einen Moment und versuche es dann noch einmal."]
        case .doseBusy:
            [developer ? "Warte, bis die laufende Gabe fertig ist, oder stoppe sie unter „Steuerung“."
                : "Warte, bis die laufende Gabe fertig ist. Im Entwicklermodus kannst du sie auch stoppen."]
        case .doseAborted:
            ["Schau unter \(messages), ob eine weitere Warnung dazugehört.",
             "Gib die fehlende Menge nicht von Hand nach, sondern warte die nächste Messung ab."]
        case .notCalibrated:
            (developer ? [] : ["Schalte in den Einstellungen unter „App und Datenschutz“ den Entwicklermodus ein."])
                + ["Öffne in den Einstellungen „Dosierung“ und tippe auf „Düngerpumpe einmessen“."]
        case .pumpOff:
            ["Schalte die Pumpe unter \(developer ? "„Steuerung“" : "„Pflege“") wieder ein."]
        case .staleValues:
            ["Warte kurz, meist gibt sich das von selbst.", "Bleibt es so, prüfe die Sensoren und starte das Gerät neu."]
        case .outOfRange:
            ["Prüfe, ob der Sensor richtig steckt und im Wasser hängt.",
             "Ist zu viel Dünger im Wasser, ersetze einen Teil durch frisches Wasser."]
        case .alarmActive:
            ["Schau unter \(messages), welche Warnung aktiv ist.", "Löse sie, danach geht das Düngen von selbst weiter."]
        case .wifiLost:
            ["Prüfe deinen Router und das WLAN.", "Sobald das WLAN zurück ist, geht es von selbst weiter."]
        case .unknownPause, .unknownWarning:
            ["Aktualisiere die App.", developer ? "Details findest du unter „Ereignisse“." : "Details findest du im Entwicklermodus unter „Ereignisse“."]
        }
    }

    private static func hint(_ metric: Metric, low: Bool) -> String {
        HomeRules.wording(metric, low: low, high: !low).hint ?? ""
    }
}

/// Suche in der Hilfe: Themen und Begriffe, in denen jedes eingegebene Wort vorkommt. Treffer im Titel stehen zuerst.
nonisolated struct HelpHits: Equatable, Sendable {
    var topics: [HelpTopic] = []
    var terms: [GlossaryEntry] = []
    var isEmpty: Bool { topics.isEmpty && terms.isEmpty }

    /// `nil` = nichts eingegeben, die Seite zeigt ihre Bereiche.
    static func search(_ query: String, developer: Bool) -> HelpHits? {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return nil }
        func matches(_ text: String) -> Bool {
            words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
        func ranked<T>(_ all: [T], title: (T) -> String, text: (T) -> String) -> [T] {
            all.filter { matches(title($0)) } + all.filter { !matches(title($0)) && matches(title($0) + " " + text($0)) }
        }
        return HelpHits(
            topics: ranked(HelpTopic.allCases, title: \.title, text: { ([$0.meaning] + $0.steps(developer: developer)).joined(separator: " ") }),
            terms: ranked(Glossary.entries(developer: developer), title: \.term, text: \.text))
    }
}

nonisolated struct GlossaryEntry: Sendable, Identifiable, Equatable {
    var term: String
    var text: String
    var id: String { term }
}

nonisolated enum Glossary {
    /// Einheiten und der Rechenwert TDS nur im Entwicklermodus.
    static func entries(developer: Bool) -> [GlossaryEntry] {
        [
            .init(term: "Nährlösung", text: "Das Wasser im Tank mit dem gelösten Dünger. Davon leben deine Kräuter."),
            .init(term: "Nährstoffgehalt (EC)", text: "Zeigt, wie viel Dünger im Wasser gelöst ist, gemessen als Leitfähigkeit\(developer ? " in mS/cm" : ""). Mehr Dünger gibt einen höheren Wert. Welche Nährstoffe es sind, sagt er nicht."),
            .init(term: "Säuregrad (pH)", text: "Sagt, ob das Wasser eher sauer oder eher basisch ist. Passt er nicht, nehmen die Kräuter Nährstoffe schlechter auf."),
            .init(term: "Warum düngt Herbs von selbst?", text: "Die Kräuter verbrauchen Nährstoffe und Wasser. Ist „Automatisch düngen“ eingeschaltet, misst das Gerät nach und gibt kleine Mengen dazu, bis der Wert wieder passt. Feste Grenzen verhindern, dass es zu viel wird."),
            .init(term: "Tauchpumpe", text: "Fördert das Wasser aus dem Tank nach oben, damit es an den Wurzeln entlangläuft."),
            .init(term: "Düngerpumpe", text: "Eine kleine Pumpe, die Dünger in genauen Mengen in den Tank gibt."),
            .init(term: "Einmessen", text: "Du misst einmal nach, wie viel die Düngerpumpe wirklich fördert. Erst dann kann das Gerät richtig dosieren."),
            .init(term: developer ? "Trockenlaufschutz" : "Warum bleibt die Pumpe aus?", text: "Ist der Tank leer oder der Wasserstand unklar, bleiben die Pumpen aus, damit sie nicht kaputtgehen."),
            .init(term: "Notprogramm", text: "Fehlt dem Gerät die Uhrzeit, läuft die Pumpe in einem festen Rhythmus, damit die Wurzeln feucht bleiben."),
            .init(term: "Entwicklermodus", text: "Zeigt Rohwerte und technische Einstellungen. Die Schutzfunktionen des Geräts bleiben auch dort aktiv."),
        ] + (developer ? [tds] : [])
    }

    private static let tds = GlossaryEntry(term: "TDS", text: "Derselbe Wert wie der Nährstoffgehalt (EC), umgerechnet in ppm (gelöste Teile). Verschiedene Messgeräte rechnen unterschiedlich um.")
}
