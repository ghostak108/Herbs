import Foundation

// Vom Zustand der App zum Schnappschuss des Widgets (C83): kurze Worte und die Frage, wann sich Schreiben lohnt. Nur in der App.

nonisolated extension WidgetSnapshot {
    /// Nur mit frischen Werten aufrufen (`DataStatus.current`), sonst bekäme ein alter Stand eine neue Uhrzeit.
    init(_ summary: HomeSummary, takenAt: Date, isSimulated: Bool) {
        // Dieselbe Auswahl wie auf Start: Auffälliges bekommt einen Platz. Die Reihenfolge bleibt hier aber fest, jeder Wert steht an seiner Stelle.
        let picked = HomeRules.peek(summary.cards, gauge: { _ in nil })
        let values = summary.cards.compactMap { card in picked.first { $0.id == card.id } }
            .map { Value(id: $0.id, title: $0.title, text: $0.text, level: $0.level, symbol: $0.symbol) }
        self.init(level: summary.level, mood: summary.mood, headline: WidgetWords.headline(summary), short: WidgetWords.short(summary), detail: WidgetWords.detail(summary),
                  values: values, takenAt: takenAt, isSimulated: isSimulated)
    }
}

nonisolated enum WidgetWords {
    /// Kurzfassung der Hauptaussage. Der Test geht alle bekannten Warnungen durch und prüft die Länge.
    static func headline(_ summary: HomeSummary) -> String {
        if summary.level == .good { return "Alles gut" }
        let full = summary.headline
        if let known = known[full] { return known }
        if full.hasPrefix("Düngen wartet") { return "Düngen wartet" }
        if full.hasSuffix("keine Messung") { return "Sensor prüfen" }
        if full.hasSuffix("Wert nicht aktuell") { return "Wert nicht aktuell" }
        // „Wassertemperatur: viel zu warm“ → „Wasser viel zu warm“
        let parts = full.split(separator: ": ", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return full }
        if parts[0] == HomeRules.title(for: .ecMsCm) { return parts[1].prefix(1).uppercased() + parts[1].dropFirst() }
        let name = [HomeRules.title(for: .waterTempC): "Wasser", HomeRules.title(for: .waterLevelPct): "Wasser", HomeRules.title(for: .ph): "pH"][parts[0]] ?? parts[0]
        let word = parts[1].components(separatedBy: " und ")[0]      // „zu warm und zu feucht“
        return "\(name) \(word)"
    }

    /// Für die Zeile über der Uhr: die Aussage, wenn sie kurz genug ist, sonst nur, wie dringend es ist. Das Zeichen steht daneben.
    static func short(_ summary: HomeSummary) -> String {
        let headline = headline(summary)
        if headline.count <= WidgetRules.maxShort { return headline }
        if detail(summary) == "Der Tank ist leer" { return "Wasser leer" }
        return switch summary.level {
        case .good: "Alles gut"
        case .settling: "Wartet"
        case .notice, .unknown: "Nachsehen"
        case .action: "Handeln"
        }
    }

    private static let known = [
        "Bitte Wasser nachfüllen": "Wasser nachfüllen",
        "Wasserstand unklar: Die Pumpe ist aus": "Wasserstand unklar",
        "Die Pumpe ist pausiert": "Pumpe pausiert",
        "Düngen noch nicht eingerichtet": "Düngen einrichten",
        "Düngen macht Pause": "Düngen macht Pause",
        "Genug Dünger für heute": "Genug für heute",
        "Genug Dünger gegeben": "Genug Dünger",
        "Die Speicherkarte hat ein Problem": "Speicherkarte prüfen",
        "Die Uhrzeit fehlt": "Uhrzeit fehlt",
        "Das Gerät meldet eine Warnung": "Warnung vom Gerät",
        "Es ist zu kalt um den Turm": "Luft zu kalt",
        "Es ist zu warm um den Turm": "Luft zu warm",
        "Die Luft ist zu trocken": "Luft zu trocken",
        "Die Luft ist zu feucht": "Luft zu feucht",
    ]

    /// Zweite Zeile im rechteckigen Widget: was genau, sonst Wasser und Temperatur.
    static func detail(_ summary: HomeSummary) -> String? {
        let water = summary.cards.first { $0.id == Metric.levelPct.rawValue }
        if summary.level != .good, let top = summary.items.first {
            if top.cardID == Metric.levelPct.rawValue, let water, water.level == .action {
                return water.word == "leer" ? "Der Tank ist leer" : "Zu wenig im Tank"
            }
            if ["keine Messung", "Wert nicht aktuell"].contains(where: top.headline.hasSuffix),
               let card = summary.cards.first(where: { $0.id == top.cardID }) { return card.title }
        }
        let temperature = summary.cards.first { $0.id == Metric.waterTempC.rawValue }?.valueText
        let parts = [water.map { "Wasser \($0.word)" }, temperature].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension WidgetLink {
    /// Tab zu einem Tipp aufs Widget. Im Entwicklermodus zeigt das Dashboard beides: Zustand und Werte.
    func section(for mode: AppMode) -> AppSection { AppSection.valid(.home, for: mode) }
}

nonisolated enum WidgetWrites {
    /// Lohnt sich ein neues Bild? Eine neue Aussage gilt sofort. Rutscht nur ein Wert hin und her (20 °C, 21 °C), höchstens einmal je Minute.
    /// Sonst rückt nur die Uhrzeit nach: alle 5 min, und beim Verlassen der App, sobald eine neue Minute angebrochen ist.
    static func isDue(old: WidgetSnapshot?, new: WidgetSnapshot, leaving: Bool) -> Bool {
        guard let old else { return true }
        if old.isSimulated != new.isSimulated || old.level != new.level || old.mood != new.mood || old.headline != new.headline { return true }
        let age = new.takenAt.timeIntervalSince(old.takenAt)
        if age < 0 { return true }      // Uhr verstellt
        if age >= 300 { return true }
        return (leaving || old.values != new.values || old.detail != new.detail) && age >= 60
    }

    /// Gehört der Stand noch zum gewählten Gerät? Ohne Kopplung verschwindet er, und Erfundenes darf nie neben einem echten Gerät stehen.
    static func keeps(_ old: WidgetSnapshot, link: LinkState) -> Bool {
        switch link {
        case .notSetUp, .needsPairing: false
        case .mock, .searching: true      // sucht noch: Die Quelle steht beim Start erst einen Moment später fest
        case .choose, .connected, .failed, .localNetworkDenied: !old.isSimulated
        }
    }
}
