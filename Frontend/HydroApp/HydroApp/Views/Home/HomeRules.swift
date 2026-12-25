import Foundation

// Klartext-Ableitung für das einfache Startbild („Meine Kräuter“): reine Logik ohne UI, damit sie ohne
// Simulator prüfbar bleibt. Eingaben sind dieselben wie beim Dashboard (Messwerte, `sensor_status`,
// Grenzwerte, `alarms`); die Bewertung selbst kommt aus `TileAssessor`, hier wird sie nur in
// Alltagssprache mit Handlungshinweis übersetzt.

/// Stufe für die einfache Ansicht. Reihenfolge = Dringlichkeit; `unknown` gilt als „nachsehen“.
/// `settling`: Etwas ruht gerade, geht aber von selbst weiter (z. B. Tagesmenge erreicht). Nichts zu tun, aber auch nicht „alles gut“.
nonisolated enum HomeLevel: Int, Sendable, Comparable, Hashable {
    case good, notice, action, unknown, settling

    static func < (a: HomeLevel, b: HomeLevel) -> Bool { a.rank < b.rank }

    /// good < settling < unknown < notice < action: ein unbekannter Zustand ist weniger dringend als eine Warnung.
    private var rank: Int {
        switch self {
        case .good: 0
        case .settling: 1
        case .unknown: 2
        case .notice: 3
        case .action: 4
        }
    }
}

/// Eine Karte („Wasser: genug“).
nonisolated struct HomeCard: Sendable, Equatable, Identifiable {
    var id: String
    var title: String
    /// Statuswort in Alltagssprache („genug“, „zu warm“).
    var word: String
    /// Messwert als Zahl (nur Temperaturen, `ValueRules.number`), sonst `nil`: Dann spricht das Wort.
    var valueText: String?
    var level: HomeLevel
    /// Handlungshinweis, nur wenn etwas zu tun ist.
    var hint: String?
    var symbol: String
    /// Kurze Aussage statt Messwert (nur Wasser: dort gibt es bewusst keine Zahl).
    var statement: String? = nil
    /// Alarmcode, dessen Hilfe zu dieser Karte passt (wie in `API.md`, z. B. `air_temp_c_high`).
    var helpCode: String? = nil
}

/// Ein Ring in der Karte, die unten auf der Bühne hervorschaut (C61): Text kurz genug für ein Viertel der Breite.
nonisolated struct PeekValue: Sendable, Equatable, Identifiable {
    var id: String
    /// Voller Name, nur gesprochen: Sichtbar steht das Symbol im Ring.
    var title: String
    var text: String
    var level: HomeLevel
    var symbol: String
    /// Füllung 0 bis 1. `nil`: Es gibt keine Lage, die das Gerät belegt (keine Messung, keine Grenzen); dann bleibt nur die Spur.
    var fill: Double?
    /// Guter Bereich auf derselben Skala, nur mit beiden Grenzen vom Gerät.
    var bandLo: Double?
    var bandHi: Double?
}

/// Knopf auf der Bühne: nur, wenn die App selbst weiterhelfen kann.
nonisolated enum HomeAction: Sendable, Equatable {
    case resumePump
    /// Führt nur zur Pflege, schaltet nichts.
    case choosePlan
    case blockHelp(AutoDosingBlockReason)
    case alarmHelp(String)

    var title: String {
        switch self {
        case .resumePump: "Weiter gießen"
        case .choosePlan: "Rhythmus wählen"
        case .blockHelp, .alarmHelp: "Was tun?"
        }
    }
}

/// Ein Punkt, der Aufmerksamkeit braucht (aus einer Karte oder einem allgemeinen Alarm).
nonisolated struct HomeItem: Sendable, Equatable {
    var level: HomeLevel
    var headline: String
    var hint: String?
    /// Karte, aus der der Punkt stammt; `nil` bei Alarmen ohne eigene Karte (nur diese braucht die Ansicht
    /// zusätzlich, die anderen stehen schon in ihrer Karte).
    var cardID: String? = nil
    var action: HomeAction? = nil
    /// Alarmcode für die Hilfe, siehe `HomeCard.helpCode`.
    var helpCode: String? = nil
    /// Einmalige Einrichtung statt Störung: eigene Pille, die Pflanze bleibt grün.
    var isSetup = false
}

nonisolated struct HomeSummary: Sendable, Equatable {
    var level: HomeLevel
    var headline: String
    var hint: String?
    var cards: [HomeCard]
    /// Alles, was nicht gut ist, dringendste zuerst (auch Alarme ohne eigene Karte).
    var items: [HomeItem]
    var action: HomeAction? = nil
    var isSetup = false

    /// Stimmung der Bühne: Was sich selbst regelt oder nur eingerichtet werden will, lässt die Pflanze nicht welken.
    var mood: HomeLevel { isSetup || level == .settling ? .good : level }
}

nonisolated enum HomeRules {
    static let goodHeadline = "Deinen Kräutern geht es gut"
    static let offlineHeadline = "Gerade keine Verbindung"
    static let offlineHint = "Das Gerät meldet sich von selbst wieder."

    /// Zustand in zwei Worten, für Start und Meldungen gleich.
    static func badge(_ summary: HomeSummary) -> String {
        if summary.isSetup { return "Einmal einrichten" }
        return switch summary.level {
        case .settling: "Regelt sich selbst"
        case .good: "Alles in Ordnung"
        case .notice: "Bald nachsehen"
        case .action: "Jetzt handeln"
        case .unknown: "Stand unbekannt"
        }
    }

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
        if card.statement != nil { old.statement = "Der Tank war zuletzt gut gefüllt." }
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
        if minutes < 60 { return "Stand vor \(minutes) \(minutes == 1 ? "Minute" : "Minuten")" }
        let hours = minutes / 60
        if hours < 24 { return "Stand vor \(hours) \(hours == 1 ? "Stunde" : "Stunden")" }
        let days = hours / 24
        return "Stand vor \(days) \(days == 1 ? "Tag" : "Tagen")"
    }

    /// Stufe für die Anzeige: Ein alter Stand ist nie „gut“, Warnungen bleiben.
    static func shown(_ level: HomeLevel, data: DataStatus) -> HomeLevel {
        data == .current || (level != .good && level != .settling) ? level : .unknown
    }

    /// - Parameters:
    ///   - thresholds: Grenzwerte aus den Einstellungen (`nil` solange nicht geladen).
    ///   - offline: keine Verbindung zum Gerät; dann ist der Zustand „unbekannt“, nicht „gut“.
    ///   - phGuard: Sperrgrenzen der Düngung; sie haben für die pH-Karte als grüner Bereich Vorrang vor dem pH-Grenzwert (`PhRules.band`).
    ///   - dosing: Einstellungen der Auto-Düngung; eingeschaltet ohne Zielwerte ist nicht „gut“.
    ///   - schedules: Zeitpläne der Pumpe (`nil` solange nicht geladen); ohne aktiven Plan ist es nicht „gut“ (wie in der Pflege, C61).
    static func summary(state: DeviceState, thresholds: MetricMap<Threshold>?, data: DataStatus, phGuard: PhGuard? = nil,
                        dosing: AutoDosingSettings? = nil, schedules: [CirculationSchedule]? = nil) -> HomeSummary {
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
        addDeviceItems(&items, state: state, dosing: dosing, schedules: schedules)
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
        return HomeSummary(level: level, headline: top.headline, hint: top.hint, cards: cards, items: items,
                           action: top.action ?? (level == .action ? helpAction(top) : nil), isSetup: top.isSetup)
    }

    /// „Jetzt handeln“ ohne Knopf ließ einen allein (C63): Jeder rote Punkt führt mindestens zur passenden Hilfe.
    private static func helpAction(_ item: HomeItem) -> HomeAction { .alarmHelp(item.helpCode ?? "") }

    /// Was nicht an Messwerten hängt: stehende Pumpe, Notprogramm und gesperrtes Düngen. Nichts davon darf „gut“ heißen.
    private static func addDeviceItems(_ items: inout [HomeItem], state: DeviceState, dosing: AutoDosingSettings?,
                                       schedules: [CirculationSchedule]?) {
        let pump = state.actuators.circulation
        let level = Metric.levelPct.rawValue
        let paused = pump.mode == .off && pump.reason != .dryRunProtection

        if pump.reason == .dryRunProtection {
            // Ersetzt den Punkt der Wasserkarte: eine Ursache, eine Aussage.
            items.removeAll { $0.cardID == level }
            let unclear = CareRules.levelUnclear(state)
            let status = CareRules.circulationStatus(pump, levelUnclear: unclear)
            items.append(HomeItem(level: .action, headline: unclear ? status.headline : "Bitte Wasser nachfüllen",
                                  hint: status.detail, cardID: level, helpCode: unclear ? "sensor_error:level_pct" : "level_empty"))
        } else if paused {
            items.append(HomeItem(level: .notice, headline: "Die Pumpe ist pausiert",
                                  hint: "Die Pflanzen bekommen gerade kein Wasser.", action: .resumePump))
        } else if pump.mode == .failsafe || pump.reason == .failsafe, !state.alarms.contains(where: { $0.code == "failsafe_active" }) {
            items.append(failsafeItem)
        } else if let schedules, !schedules.contains(where: \.enabled), !CareRules.planRests(pump) {
            items.append(HomeItem(level: .notice, headline: "Kein Zeitplan aktiv",
                                  hint: "Die Pumpe startet nicht von selbst.", action: .choosePlan))
        }

        if let setup = AutoDosingRules.setupNotice(dosing) {
            items.append(HomeItem(level: setup.level, headline: "Düngen noch nicht eingerichtet", hint: "Die Zielwerte fehlen. Einstellen lassen sie sich in der App noch nicht."))
        } else if let blocked = AutoDosingRules.blockedNotice(state.autoDosing) {
            // Dieselbe Ursache steht schon da (leerer Tank, stehende Pumpe, Warnung): nicht doppelt zählen.
            let covered: Bool = switch state.autoDosing?.reason {
            case .tankEmpty: items.contains { $0.cardID == level }
            case .pumpOff: paused
            case .alarmActive: !items.isEmpty
            default: false
            }
            // Eigene `cardID`: Die Werte-Seite zeigt dafür schon die Karte „Automatisch düngen“.
            if !covered {
                let reason = state.autoDosing?.reason ?? .unknown
                let setup = reason == .notCalibrated
                items.append(HomeItem(level: blocked.level, headline: AutoDosingRules.shortTitle(reason), hint: blocked.detail,
                                      cardID: "auto_dosing", action: setup || blocked.level == .action ? .blockHelp(reason) : nil, isSetup: setup))
            }
        }
    }

    private static var failsafeItem: HomeItem {
        HomeItem(level: .action, headline: "Notprogramm läuft", hint: CareRules.failsafeDetail, action: .alarmHelp("failsafe_active"))
    }

    // MARK: Karten

    /// Reihenfolge der Karten. pH, Luft und Licht erscheinen nur, wenn das Gerät den Sensor meldet. `.airTempC` steht für die gemeinsame Karte „Luft“ (Temperatur und Feuchte).
    private static let cardMetrics: [Metric] = [.levelPct, .ecMsCm, .waterTempC, .airTempC, .lux, .ph]

    /// Braucht die Karte einen Blick? Dann steht sie auf der Werte-Seite einzeln über der Übersicht. Ein alter, zuletzt guter Stand
    /// (`unknown` ohne Hinweis) bleibt in der Übersicht.
    static func needsAttention(_ card: HomeCard) -> Bool { card.level > .unknown || card.hint != nil }

    /// Auffällige Karten, dringendste zuerst; bei gleicher Stufe bleibt die gewohnte Reihenfolge.
    static func attention(_ cards: [HomeCard]) -> [HomeCard] {
        cards.enumerated().filter { needsAttention($0.element) }
            .sorted { $0.element.level == $1.element.level ? $0.offset < $1.offset : $0.element.level > $1.element.level }
            .map(\.element)
    }

    /// Höchstens `limit` Ringe: Auffälliges zuerst, danach die gewohnte Reihenfolge (Wasser, Nährstoffe, Wassertemperatur, dann Luft, Licht
    /// oder pH). Nicht verbaute Sensoren haben keine Karte und fehlen deshalb auch hier.
    static func peek(_ cards: [HomeCard], limit: Int = 4, gauge: (HomeCard) -> RangeGauge?) -> [PeekValue] {
        (attention(cards) + cards.filter { !needsAttention($0) }).prefix(limit).map { card in
            let range = gauge(card)
            return PeekValue(id: card.id, title: card.title, text: peekText(card), level: card.level, symbol: card.symbol,
                             // Schritte von 2 %: Feineres sieht man am Ring nicht, es ließe ihn aber alle paar Sekunden neu zeichnen.
                             fill: card.id == Metric.levelPct.rawValue ? waterFill(card) : range.map { ($0.position * 50).rounded() / 50 },
                             bandLo: range?.bandLo, bandHi: range?.bandHi)
        }
    }

    /// Der Schwimmer kennt nur voll oder leer: ganzer oder leerer Ring, nie ein erfundener Zwischenstand.
    private static func waterFill(_ card: HomeCard) -> Double? {
        if card.statement != nil { return 1 }       // „genug“, auch als letzter Stand
        return card.level == .action ? 0 : nil
    }

    /// Temperatur als Zahl, alles andere als Wort. Auffälliges immer als Wort („zu warm“), sonst müsste man die Zahl deuten.
    /// „zuletzt“ entfällt: Dass der Stand alt ist, sagen die graue Farbe und die Aussage darüber.
    private static func peekText(_ card: HomeCard) -> String {
        if !needsAttention(card), let value = card.valueText { return value }
        let word = card.word.replacingOccurrences(of: "zuletzt ", with: "").replacingOccurrences(of: " Dünger", with: "")
            .replacingOccurrences(of: "Licht an", with: "an").replacingOccurrences(of: "gerade dunkel", with: "dunkel")
            .replacingOccurrences(of: "keine Messung", with: "unklar")
        return word.count > 14 ? "nachsehen" : word      // z. B. „zu warm und zu feucht“
    }

    /// Satz unter dem Titel „Werte“: zählt, was einen Blick braucht. Er spricht nur über die Werte, nicht über Pumpe oder Zeitplan.
    static func valuesLine(_ cards: [HomeCard], data: DataStatus) -> CareLine {
        guard !cards.isEmpty else { return CareLine(.unknown, "Noch keine Werte") }
        let open = attention(cards)
        guard let worst = open.first else {
            return data == .current ? CareLine(.good, "Alle Werte gut", "gerade gemessen") : CareLine(.unknown, "Nicht aktuell", "das war der letzte Stand")
        }
        let level: HomeLevel = worst.level == .unknown ? .notice : worst.level
        var line = CareLine(level, open.count == 1 ? "Ein Wert" : "\(open.count) Werte")
        line.rest = open.count == 1 ? " braucht einen Blick" : " brauchen einen Blick"
        return line
    }

    /// Balken mit dem guten Bereich aus den Grenzwerten des Geräts. `nil` ohne beide Grenzen: Die App erfindet keinen Bereich.
    /// Die Karte „Luft“ zeigt die Temperatur; liegt das Problem an der Feuchte, entfällt der Balken (er stünde sonst im Grünen).
    static func gauge(for card: HomeCard, state: DeviceState, thresholds: MetricMap<Threshold>?, phGuard: PhGuard?) -> RangeGauge? {
        guard let metric = cardMetric(ofID: card.id), let value = state.measurements[metric], value.isFinite else { return nil }
        if metric == .ph {
            return PhRules.gauge(value: value, phGuard: phGuard, threshold: thresholds?[.ph]).map {
                RangeGauge(position: $0.position, bandLo: $0.bandLo, bandHi: $0.bandHi, hasBand: $0.hasBand)
            }
        }
        guard [.ecMsCm, .waterTempC, .airTempC].contains(metric), let gauge = RangeGauge(value: value, threshold: thresholds?[metric]) else { return nil }
        if metric == .airTempC, card.level != .good, card.hint != nil, gauge.contains { return nil }
        return gauge
    }

    /// Karten, zu denen der einfache Verlauf eine Kurve hat (Tippen öffnet ihn). Der Wasserstand hat keine.
    static func opensHistory(cardID id: String) -> Bool {
        // Gleiche Auswahl wie `SimpleHistoryRules.metrics(sensors:)` (die Karte „Luft“ trägt die ID der Lufttemperatur); der Test hält beide gleich.
        // Ohne pH: Dieses Diagramm gibt es nur im Entwicklermodus (Noah, 2026-12-23).
        [Metric.ecMsCm, .waterTempC, .airTempC, .lux].map(\.rawValue).contains(id)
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
        let valueText = value.flatMap { ValueRules.number($0, for: metric) }

        // Ohne verwertbaren Wert: ehrlich „unbekannt“ statt „gut“. Licht ohne jede Angabe bleibt weg.
        if status == .error || status == .missing || value == nil {
            if metric == .lux, status == nil || status == .unknown { return nil }
            return HomeCard(id: metric.rawValue, title: title, word: "keine Messung", valueText: nil, level: .unknown,
                            // Ohne sicheren Füllstand steht die Pumpe (API.md Abschnitt 6, Regel 1): hier nicht „läuft weiter“ sagen.
                            hint: metric == .levelPct ? "Prüfe den Schwimmer im Tank. Bis der Wasserstand klar ist, bleibt die Pumpe aus."
                                : "Prüfe, ob der Sensor richtig steckt. Das Gerät läuft trotzdem weiter.", symbol: symbol)
        }
        guard let value else { return nil }

        let codes = Set(state.alarms.map(\.code))
        let light = ValueRules.verdict(value, for: metric, threshold: threshold, outOfRange: status == .outOfRange)
        let low = light.side == .low || codes.contains("\(metric.rawValue)_low")
        let high = light.side == .high || codes.contains("\(metric.rawValue)_high")
        let critical = state.alarms.contains { AlarmText.metric(of: $0.code) == metric && $0.severity == .critical }

        // Wasserstand: nur „genug“ oder „zu wenig“ (Schwimmer und Prozentwert werden gleich behandelt).
        if metric == .levelPct {
            if codes.contains("level_empty") || value <= 0 {
                return HomeCard(id: metric.rawValue, title: title, word: "leer", valueText: nil, level: .action,
                                hint: "Fülle jetzt Wasser nach. Die Pumpe bleibt so lange aus.",
                                symbol: symbol, helpCode: "level_empty")
            }
            if TileAssessor.levelIsLow(value: value, threshold: threshold) || low {
                return HomeCard(id: metric.rawValue, title: title, word: "zu wenig", valueText: nil, level: .action,
                                hint: "Fülle Wasser nach, bis die Anzeige wieder „genug“ zeigt.", symbol: symbol, helpCode: "level_pct_low")
            }
            // Ein alter Wert darf nicht „genug“ heißen.
            if status == .stale {
                return HomeCard(id: metric.rawValue, title: title, word: "nicht aktuell", valueText: nil, level: .notice,
                                hint: "Der Sensor hat gerade keinen neuen Wert geliefert. Schau selbst in den Tank.", symbol: symbol)
            }
            return HomeCard(id: metric.rawValue, title: title, word: "genug", valueText: nil, level: .good, hint: nil, symbol: symbol,
                            statement: "Der Tank ist gut gefüllt.")
        }

        let (word, hint) = wording(metric, low: low, high: high)
        if low || high {
            // Rot nur mit frischem Wert: Ein alter sagt nicht, wie schlimm es jetzt ist.
            let red = light.level == .action && status != .stale
            return HomeCard(id: metric.rawValue, title: title, word: red ? ValueRules.stronger(word) : word, valueText: valueText,
                            level: critical || red ? .action : .notice, hint: hint, symbol: symbol,
                            helpCode: "\(metric.rawValue)_\(low ? "low" : "high")")
        }
        if status == .stale {
            return HomeCard(id: metric.rawValue, title: title, word: "nicht aktuell", valueText: valueText, level: .notice,
                            hint: "Es kam kein neuer Wert. Schau in ein paar Minuten noch einmal nach.",
                            symbol: symbol)
        }
        // Licht ohne Grenzwert: nur beschreiben, nicht bewerten (nachts ist „dunkel“ normal, nichts zu tun).
        let finalWord = (metric == .lux) ? (value < darkBelowLux ? "gerade dunkel" : "Licht an") : word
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
        let valueText = present.compactMap { m in state.measurements[m].flatMap { ValueRules.number($0, for: m) } }.first
        if present.count < parts.count {
            return HomeCard(id: id, title: title, word: "ein Wert fehlt", valueText: valueText, level: .notice,
                            hint: "Prüfe, ob der Sensor richtig steckt. Das Gerät läuft trotzdem weiter.", symbol: symbol)
        }

        let codes = Set(state.alarms.map(\.code))
        var words = [String](), hints = [String](), critical = false, helpCode: String?
        for m in present {
            let value = state.measurements[m] ?? 0
            let t = thresholds?[m]
            let light = ValueRules.verdict(value, for: m, threshold: t, outOfRange: state.sensorStatus[m] == .outOfRange)
            let low = light.side == .low || codes.contains("\(m.rawValue)_low")
            let high = light.side == .high || codes.contains("\(m.rawValue)_high")
            guard low || high else { continue }
            let (word, hint) = airWording(m, low: low)
            let red = light.level == .action && state.sensorStatus[m] != .stale
            words.append(red ? ValueRules.stronger(word) : word)
            helpCode = helpCode ?? "\(m.rawValue)_\(low ? "low" : "high")"
            critical = critical || red
            if let hint, !hints.contains(hint) { hints.append(hint) }
            critical = critical || state.alarms.contains { AlarmText.metric(of: $0.code) == m && $0.severity == .critical }
        }
        if !words.isEmpty {
            return HomeCard(id: id, title: title, word: words.joined(separator: " und "), valueText: valueText,
                            level: critical ? .action : .notice, hint: hints.joined(separator: " "), symbol: symbol, helpCode: helpCode)
        }
        if present.contains(where: { state.sensorStatus[$0] == .stale }) {
            return HomeCard(id: id, title: title, word: "nicht aktuell", valueText: valueText, level: .notice,
                            hint: "Es kam kein neuer Wert. Schau in ein paar Minuten noch einmal nach.", symbol: symbol)
        }
        return HomeCard(id: id, title: title, word: "angenehm", valueText: valueText, level: .good, hint: nil, symbol: symbol)
    }

    static func airWording(_ metric: Metric, low: Bool) -> (word: String, hint: String?) {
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
        if card.id == Metric.levelPct.rawValue, card.level == .action {
            headline = "Bitte Wasser nachfüllen"
        } else if card.word == "keine Messung" {
            headline = "\(card.title): keine Messung"
        } else if card.word == "nicht aktuell" {
            headline = "\(card.title): Wert nicht aktuell"
        } else {
            headline = "\(card.title): \(card.word)"
        }
        return HomeItem(level: card.level, headline: headline, hint: card.hint, cardID: card.id, helpCode: card.helpCode)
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

    static func wording(_ metric: Metric, low: Bool, high: Bool) -> (word: String, hint: String?) {
        switch metric {
        case .ecMsCm:
            if low { return ("zu wenig Dünger", "Gib Dünger dazu. Wie viel, steht auf der Flasche.") }
            if high { return ("zu viel Dünger", "Ersetze einen Teil der Nährlösung durch frisches Wasser.") }
            return ("gut", nil)
        case .waterTempC:
            if low { return ("zu kalt", "Stelle den Turm an einen wärmeren Ort.") }
            if high { return ("zu warm", "Stelle den Turm kühler oder schattiger auf.") }
            return ("angenehm", nil)
        case .lux:
            if low { return ("zu dunkel", "Stelle den Turm heller auf oder schalte deine Pflanzenlampe ein.") }
            if high { return ("zu hell", "Schütze die Kräuter vor praller Sonne.") }
            return ("hell", nil)
        case .ph:
            if low { return ("zu sauer", "Prüfe ihn mit einem pH-Messgerät und gleiche ihn mit einem pH-Mittel aus.") }
            if high { return ("zu basisch", "Prüfe ihn mit einem pH-Messgerät und gleiche ihn mit einem pH-Mittel aus.") }
            return ("passt", nil)
        default:
            return ("in Ordnung", nil)
        }
    }

    /// Alarme ohne eigene Karte.
    static func generalItem(for alarm: Alarm) -> HomeItem {
        var item = generalText(for: alarm)
        item.helpCode = alarm.code
        return item
    }

    private static func generalText(for alarm: Alarm) -> HomeItem {
        let level: HomeLevel = alarm.severity == .critical ? .action : .notice
        switch alarm.code {
        case "dosing_limit_reached":
            return HomeItem(level: .settling, headline: "Genug Dünger gegeben",
                            hint: "Später geht es von selbst weiter.")
        case "sd_error":
            return HomeItem(level: .notice, headline: "Die Speicherkarte hat ein Problem",
                            hint: "Das Gerät läuft weiter, der Verlauf wird aber vielleicht nicht gespeichert.")
        case "time_not_set":
            return HomeItem(level: .notice, headline: "Die Uhrzeit fehlt",
                            hint: "Ohne Uhrzeit laufen die Zeitpläne nicht richtig. Das Gerät braucht dafür einmal WLAN.")
        case "failsafe_active":
            return failsafeItem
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
                        hint: "Details findest du im Entwicklermodus unter „Ereignisse“. Du schaltest ihn in den Einstellungen unter „App und Datenschutz“ ein.")
    }
}
