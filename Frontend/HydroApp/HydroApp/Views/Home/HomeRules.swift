import Foundation

// Klartext-Ableitung für das einfache Startbild („Meine Kräuter“): reine Logik ohne UI, damit sie ohne
// Simulator prüfbar bleibt. Eingaben sind dieselben wie beim Dashboard (Messwerte, `sensor_status`,
// Grenzwerte, `alarms`); die Bewertung selbst kommt aus `TileAssessor`, hier wird sie nur in
// Alltagssprache mit Handlungshinweis übersetzt.

/// Stufe für die einfache Ansicht. Reihenfolge = Dringlichkeit; `unknown` gilt als „nachsehen“.
nonisolated enum HomeLevel: Int, Sendable, Comparable, Hashable {
    case good, notice, action, unknown

    static func < (a: HomeLevel, b: HomeLevel) -> Bool { a.rank < b.rank }

    /// good < unknown < notice < action: ein unbekannter Zustand ist weniger dringend als eine Warnung.
    private var rank: Int {
        switch self {
        case .good: 0
        case .unknown: 1
        case .notice: 2
        case .action: 3
        }
    }
}

/// Eine Karte („Wasser: genug“).
nonisolated struct HomeCard: Sendable, Equatable, Identifiable {
    var id: String
    var title: String
    /// Statuswort in Alltagssprache („genug“, „zu warm“).
    var word: String
    /// Messwert mit Einheit, `nil` wenn keiner vorliegt.
    var valueText: String?
    var level: HomeLevel
    /// Handlungshinweis, nur wenn etwas zu tun ist.
    var hint: String?
    var symbol: String
    /// Kurze Aussage statt Messwert (nur Wasser: dort gibt es bewusst keine Zahl).
    var statement: String? = nil
}

/// Ein Punkt, der Aufmerksamkeit braucht (aus einer Karte oder einem allgemeinen Alarm).
nonisolated struct HomeItem: Sendable, Equatable {
    var level: HomeLevel
    var headline: String
    var hint: String?
    /// Karte, aus der der Punkt stammt; `nil` bei Alarmen ohne eigene Karte (nur diese braucht die Ansicht
    /// zusätzlich, die anderen stehen schon in ihrer Karte).
    var cardID: String? = nil
}

nonisolated struct HomeSummary: Sendable, Equatable {
    var level: HomeLevel
    var headline: String
    var hint: String?
    var cards: [HomeCard]
    /// Alles, was nicht gut ist, dringendste zuerst (auch Alarme ohne eigene Karte).
    var items: [HomeItem]
}

nonisolated enum HomeRules {
    static let goodHeadline = "Deinen Kräutern geht es gut"
    static let offlineHeadline = "Gerade keine Verbindung"
    static let offlineHint = "Das Gerät meldet sich von selbst wieder."

    /// Hauptaussage, solange die Werte nicht frisch sind; `nil` bei `current` (dann sprechen die Werte selbst).
    static func notCurrent(_ data: DataStatus) -> (headline: String, hint: String)? {
        switch data {
        case .current: nil
        case .updating: ("Wird aktualisiert", "Einen Moment.")
        case .outdated: ("Werte nicht aktuell", "Die App fragt weiter nach.")
        case .faulty: ("Werte nicht lesbar",
                       "Bleibt das so, starte dein Herbs neu.")
        case .offline: (offlineHeadline, offlineHint)
        }
    }

    /// Karte mit altem Stand: „zuletzt genug“ in neutraler Farbe statt „genug“ in Grün. Warnungen bleiben Warnungen.
    private static func aged(_ card: HomeCard) -> HomeCard {
        guard card.level != .unknown else { return card }
        var old = card
        old.word = "zuletzt \(card.word)"
        if card.level == .good { old.level = .unknown }
        return old
    }

    /// „Stand vor 3 Min“: wie alt der letzte vom Gerät empfangene Zustand ist (nur sinnvoll ohne Verbindung).
    /// `nil`, wenn noch nie ein Zustand ankam. Uhr kommt von außen, damit die Regel testbar bleibt.
    static func staleText(since: Date?, now: Date) -> String? {
        guard let since else { return nil }
        let seconds = max(0, now.timeIntervalSince(since).clampedInt)
        if seconds < 60 { return "Stand von gerade eben" }
        let minutes = seconds / 60
        if minutes < 60 { return "Stand vor \(minutes) Min" }
        let hours = minutes / 60
        if hours < 24 { return "Stand vor \(hours) Std" }
        let days = hours / 24
        return "Stand vor \(days) \(days == 1 ? "Tag" : "Tagen")"
    }

    /// - Parameters:
    ///   - thresholds: Grenzwerte aus den Einstellungen (`nil` solange nicht geladen).
    ///   - offline: keine Verbindung zum Gerät; dann ist der Zustand „unbekannt“, nicht „gut“.
    ///   - phGuard: Sperrgrenzen der Düngung; sie haben für die pH-Karte als grüner Bereich Vorrang vor dem pH-Grenzwert (`PhRules.band`).
    static func summary(state: DeviceState, thresholds: MetricMap<Threshold>?, data: DataStatus, phGuard: PhGuard? = nil) -> HomeSummary {
        let cards = cardMetrics.compactMap { card(for: $0, state: state, thresholds: thresholds, phGuard: phGuard) }

        var items = cards.compactMap(item(from:))
        // Alarme ohne eigene Karte (Luft, Speicherkarte, Uhr, Sicherheitsmodus, unbekannte Codes).
        var covered = Set(cards.compactMap { cardMetric(ofID: $0.id) })
        if covered.contains(.airTempC) { covered.insert(.airHumidityPct) }   // die Karte „Luft“ deckt beide Luftwerte ab
        var seen = Set<String>()
        for alarm in state.alarms {
            if let metric = AlarmText.metric(of: alarm.code), covered.contains(metric) { continue }
            let entry = generalItem(for: alarm)
            if seen.insert(entry.headline).inserted { items.append(entry) }
        }
        items.sort { $0.level > $1.level }

        if let notice = notCurrent(data) {
            return HomeSummary(level: .unknown, headline: notice.headline, hint: notice.hint, cards: cards.map(aged),
                               items: items.filter { $0.level != .good })
        }
        guard let top = items.first, top.level != .good else {
            return HomeSummary(level: .good, headline: goodHeadline, hint: nil, cards: cards, items: [])
        }
        // `unknown`-Punkte (Sensor ohne Wert) zeigen wir als Hinweis, nicht als Alarm.
        let level: HomeLevel = top.level == .unknown ? .notice : top.level
        return HomeSummary(level: level, headline: top.headline, hint: top.hint, cards: cards, items: items)
    }

    // MARK: Karten

    /// Reihenfolge der Karten. pH, Luft und Licht erscheinen nur, wenn das Gerät den Sensor meldet. `.airTempC` steht für die gemeinsame Karte „Luft“ (Temperatur und Feuchte).
    private static let cardMetrics: [Metric] = [.levelPct, .ecMsCm, .waterTempC, .airTempC, .lux, .ph]

    /// Karten, zu denen der einfache Verlauf eine Kurve hat (Tippen öffnet ihn). Der Wasserstand hat keine.
    static func opensHistory(cardID id: String) -> Bool {
        // Gleiche Auswahl wie `SimpleHistoryRules.metrics(sensors:)` (die Karte „Luft“ trägt die ID der Lufttemperatur); der Test hält beide gleich.
        [Metric.ecMsCm, .waterTempC, .ph, .airTempC, .lux].map(\.rawValue).contains(id)
    }

    private static func cardMetric(ofID id: String) -> Metric? { Metric(rawValue: id) }

    static func card(for metric: Metric, state: DeviceState, thresholds: MetricMap<Threshold>?, phGuard: PhGuard? = nil) -> HomeCard? {
        if metric == .airTempC { return airCard(state: state, thresholds: thresholds) }
        let status = state.sensorStatus[metric]
        // Nicht verbaut = kein Pflanzenthema, keine Karte.
        if status == .notInstalled { return nil }
        // Licht nur mit gemeldetem Sensor (fehlender Status = Gerät kennt ihn nicht).
        if metric == .lux, !ClimateRules.isShown(status) { return nil }

        let value = state.measurements[metric]
        var threshold = thresholds?[metric]
        if metric == .ph, let band = PhRules.band(phGuard: phGuard, threshold: threshold) {
            threshold = Threshold(min: band.lo, max: band.hi)
        }
        let title = Self.title(for: metric)
        let symbol = Self.symbol(for: metric)
        let valueText = value.map { text(value: $0, metric: metric) }

        // Ohne verwertbaren Wert: ehrlich „unbekannt“ statt „gut“. Licht ohne jede Angabe bleibt weg.
        if status == .error || status == .missing || value == nil {
            if metric == .lux, status == nil || status == .unknown { return nil }
            return HomeCard(id: metric.rawValue, title: title, word: "keine Messung", valueText: nil, level: .unknown,
                            hint: "Prüfe, ob der Sensor richtig steckt. Das Gerät läuft trotzdem weiter.", symbol: symbol)
        }
        guard let value else { return nil }

        let codes = Set(state.alarms.map(\.code))
        let low = (threshold?.min.map { value < $0 } ?? false) || codes.contains("\(metric.rawValue)_low")
        let high = (threshold?.max.map { value > $0 } ?? false) || codes.contains("\(metric.rawValue)_high")
        let critical = state.alarms.contains { AlarmText.metric(of: $0.code) == metric && $0.severity == .critical }

        // Wasserstand: nur „genug“ oder „zu wenig“ (Schwimmer und Prozentwert werden gleich behandelt).
        if metric == .levelPct {
            if codes.contains("level_empty") || value <= 0 {
                return HomeCard(id: metric.rawValue, title: title, word: "leer", valueText: nil, level: .action,
                                hint: "Fülle jetzt Wasser nach. Die Pumpe bleibt zur Sicherheit aus, bis wieder genug Wasser da ist.",
                                symbol: symbol)
            }
            if TileAssessor.levelIsLow(value: value, threshold: threshold) || low {
                return HomeCard(id: metric.rawValue, title: title, word: "zu wenig", valueText: nil, level: .action,
                                hint: "Fülle Wasser nach, bis die Anzeige wieder „genug“ zeigt.", symbol: symbol)
            }
            return HomeCard(id: metric.rawValue, title: title, word: "genug", valueText: nil, level: .good, hint: nil, symbol: symbol,
                            statement: "Der Tank ist gut gefüllt.")
        }

        let (word, hint) = wording(metric, low: low, high: high)
        if low || high {
            return HomeCard(id: metric.rawValue, title: title, word: word, valueText: valueText,
                            level: critical ? .action : .notice, hint: hint, symbol: symbol)
        }
        if status == .stale {
            return HomeCard(id: metric.rawValue, title: title, word: "nicht aktuell", valueText: valueText, level: .notice,
                            hint: "Der Sensor hat gerade keinen neuen Wert geliefert. Schau in ein paar Minuten noch einmal nach.",
                            symbol: symbol)
        }
        // Licht ohne Grenzwert: nur beschreiben, nicht bewerten (nachts ist „dunkel“ normal, nichts zu tun).
        let finalWord = (metric == .lux) ? (value < darkBelowLux ? "gerade dunkel" : "hell") : word
        return HomeCard(id: metric.rawValue, title: title, word: finalWord, valueText: valueText, level: .good, hint: nil, symbol: symbol)
    }

    /// Karte „Luft“: Temperatur und Feuchte aus demselben Klimasensor. Nur mit gemeldetem Sensor; die Bewertung nutzt wie überall die
    /// Grenzwerte und Alarme des Geräts (keine eigenen Zahlen). Fehlt nur ein Wert, bleibt die Karte mit einem Hinweis sichtbar.
    private static func airCard(state: DeviceState, thresholds: MetricMap<Threshold>?) -> HomeCard? {
        let parts: [Metric] = [.airTempC, .airHumidityPct]
        guard parts.contains(where: { ClimateRules.isShown(state.sensorStatus[$0]) }) else { return nil }
        let id = Metric.airTempC.rawValue, title = "Luft", symbol = symbol(for: .airTempC)

        func usable(_ m: Metric) -> Bool {
            guard state.measurements[m] != nil else { return false }
            let st = state.sensorStatus[m]
            return st != .error && st != .missing && st != .notInstalled
        }
        let present = parts.filter(usable)
        guard !present.isEmpty else {
            return HomeCard(id: id, title: title, word: "keine Messung", valueText: nil, level: .unknown,
                            hint: "Prüfe, ob der Sensor richtig steckt. Das Gerät läuft trotzdem weiter.", symbol: symbol)
        }
        let valueText = present.compactMap { m in state.measurements[m].map { text(value: $0, metric: m) } }.joined(separator: " · ")
        if present.count < parts.count {
            return HomeCard(id: id, title: title, word: "ein Wert fehlt", valueText: valueText, level: .notice,
                            hint: "Prüfe, ob der Sensor richtig steckt. Das Gerät läuft trotzdem weiter.", symbol: symbol)
        }

        let codes = Set(state.alarms.map(\.code))
        var words = [String](), hints = [String](), critical = false
        for m in present {
            let value = state.measurements[m] ?? 0
            let t = thresholds?[m]
            let low = (t?.min.map { value < $0 } ?? false) || codes.contains("\(m.rawValue)_low")
            let high = (t?.max.map { value > $0 } ?? false) || codes.contains("\(m.rawValue)_high")
            guard low || high else { continue }
            let (word, hint) = airWording(m, low: low)
            words.append(word)
            if let hint, !hints.contains(hint) { hints.append(hint) }
            critical = critical || state.alarms.contains { AlarmText.metric(of: $0.code) == m && $0.severity == .critical }
        }
        if !words.isEmpty {
            return HomeCard(id: id, title: title, word: words.joined(separator: " und "), valueText: valueText,
                            level: critical ? .action : .notice, hint: hints.joined(separator: " "), symbol: symbol)
        }
        if present.contains(where: { state.sensorStatus[$0] == .stale }) {
            return HomeCard(id: id, title: title, word: "nicht aktuell", valueText: valueText, level: .notice,
                            hint: "Der Sensor hat gerade keinen neuen Wert geliefert. Schau in ein paar Minuten noch einmal nach.", symbol: symbol)
        }
        return HomeCard(id: id, title: title, word: "angenehm", valueText: valueText, level: .good, hint: nil, symbol: symbol)
    }

    private static func airWording(_ metric: Metric, low: Bool) -> (word: String, hint: String?) {
        switch metric {
        case .airHumidityPct:
            low ? ("zu trocken", "Lüfte nicht zu stark oder stelle den Turm geschützter auf.") : ("zu feucht", "Lüfte den Raum.")
        default:
            low ? ("zu kalt", "Stelle den Turm an einen wärmeren Ort.") : ("zu warm", "Stelle den Turm kühler oder schattiger auf.")
        }
    }

    /// Unter diesem Wert heißt das Licht „gerade dunkel“, solange kein Grenzwert verletzt ist (Annahme, kein Messwert-Standard).
    static let darkBelowLux = 100.0

    private static func item(from card: HomeCard) -> HomeItem? {
        guard card.level != .good else { return nil }
        let headline: String
        if card.id == Metric.levelPct.rawValue {
            headline = "Bitte Wasser nachfüllen"
        } else if card.word == "keine Messung" {
            headline = "\(card.title): keine Messung"
        } else if card.word == "nicht aktuell" {
            headline = "\(card.title): Wert nicht aktuell"
        } else {
            headline = "\(card.title): \(card.word)"
        }
        return HomeItem(level: card.level, headline: headline, hint: card.hint, cardID: card.id)
    }

    // MARK: Texte

    static func title(for metric: Metric) -> String {
        switch metric {
        case .levelPct: "Wasser"
        case .ecMsCm: "Nährstoffe"
        case .waterTempC: "Wassertemperatur"
        case .lux: "Licht"
        case .ph: "Säuregrad (pH)"
        case .airTempC: "Lufttemperatur"
        case .airHumidityPct: "Luftfeuchte"
        case .airPressureHpa: "Luftdruck"
        case .waterLevelPct: "Wasserstand"
        }
    }

    static func symbol(for metric: Metric) -> String {
        switch metric {
        case .levelPct: "drop.fill"
        case .ecMsCm: "leaf.fill"
        case .waterTempC: "thermometer.medium"
        case .lux: "sun.max.fill"
        case .ph: "testtube.2"
        case .airTempC: "thermometer.sun"
        case .airHumidityPct: "humidity"
        case .airPressureHpa: "gauge.medium"
        case .waterLevelPct: "water.waves"
        }
    }

    /// Wert für die Karte. Temperatur ohne Nachkommastelle („21 °C“), Rest wie im Dashboard.
    private static func text(value: Double, metric: Metric) -> String {
        switch metric {
        case .waterTempC, .airTempC: "\(MetricFormat.number(value, decimals: 0)) °C"
        default: MetricFormat.withUnit(value, for: metric)
        }
    }

    static func wording(_ metric: Metric, low: Bool, high: Bool) -> (word: String, hint: String?) {
        switch metric {
        case .ecMsCm:
            if low { return ("zu wenig Dünger", "Gib etwas Dünger dazu.") }
            if high { return ("zu viel Dünger", "Fülle etwas Wasser nach, das verdünnt die Nährlösung.") }
            return ("gut", nil)
        case .waterTempC:
            if low { return ("zu kalt", "Stelle den Turm an einen wärmeren Ort.") }
            if high { return ("zu warm", "Stelle den Turm kühler oder schattiger auf.") }
            return ("angenehm", nil)
        case .lux:
            if low { return ("zu dunkel", "Stelle den Turm heller auf oder schalte das Licht ein.") }
            if high { return ("sehr hell", "Schütze die Kräuter vor praller Sonne.") }
            return ("hell", nil)
        case .ph:
            if low { return ("zu sauer", "Der Säuregrad liegt außerhalb des Bereichs. Prüfe ihn mit einem pH-Messgerät und gleiche ihn aus.") }
            if high { return ("zu basisch", "Der Säuregrad liegt außerhalb des Bereichs. Prüfe ihn mit einem pH-Messgerät und gleiche ihn aus.") }
            return ("passt", nil)
        default:
            return ("in Ordnung", nil)
        }
    }

    /// Alarme ohne eigene Karte.
    static func generalItem(for alarm: Alarm) -> HomeItem {
        let level: HomeLevel = alarm.severity == .critical ? .action : .notice
        switch alarm.code {
        case "dosing_limit_reached":
            return HomeItem(level: .notice, headline: "Heute wurde genug Dünger gegeben",
                            hint: "Das Gerät dosiert später von selbst wieder.")
        case "sd_error":
            return HomeItem(level: .notice, headline: "Die Speicherkarte hat ein Problem",
                            hint: "Das Gerät läuft weiter, der Verlauf wird aber vielleicht nicht gespeichert.")
        case "time_not_set":
            return HomeItem(level: .notice, headline: "Die Uhrzeit fehlt",
                            hint: "Ohne Uhrzeit laufen die Zeitpläne nicht richtig. Das Gerät braucht dafür einmal WLAN.")
        case "failsafe_active":
            return HomeItem(level: .action, headline: "Das Gerät hat sich zur Sicherheit abgeschaltet",
                            hint: "Prüfe Wasser, Schläuche und Kabel. Danach meldet es sich wieder.")
        default:
            break
        }
        if let metric = AlarmText.metric(of: alarm.code) {
            if alarm.code.hasPrefix("sensor_error:") {
                return HomeItem(level: .notice, headline: "\(title(for: metric)): keine Messung",
                                hint: "Prüfe, ob der Sensor richtig steckt.")
            }
            let low = alarm.code.hasSuffix("_low")
            switch metric {
            case .airTempC:
                return HomeItem(level: level, headline: low ? "Es ist zu kalt um den Turm" : "Es ist zu warm um den Turm",
                                hint: low ? "Stelle den Turm an einen wärmeren Ort." : "Stelle den Turm kühler oder schattiger auf.")
            case .airHumidityPct:
                return HomeItem(level: level, headline: low ? "Die Luft ist zu trocken" : "Die Luft ist zu feucht",
                                hint: low ? "Lüfte nicht zu stark oder stelle den Turm geschützter auf." : "Lüfte den Raum.")
            default:
                return HomeItem(level: level, headline: "\(title(for: metric)): \(low ? "zu niedrig" : "zu hoch")", hint: nil)
            }
        }
        // Unbekannter Code: nicht raten, nur freundlich weiterleiten.
        return HomeItem(level: level, headline: "Das Gerät meldet eine Warnung",
                        hint: "Details findest du im Entwicklermodus (Einstellungen).")
    }
}
