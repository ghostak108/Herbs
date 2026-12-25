import Foundation

// Reine Logik der Einstellungen (nur Foundation, testbar ohne UI).
// Wichtig: Die App prüft hier nur **Eingaben** (Hinweise, Grenzen aus `hard_limits`). Verbindlich ist die
// Prüfung der Firmware (`422 validation_failed`, API.md Abschnitt 8).

/// Eine einzelne Änderung am Entwurf. Feingranular, damit der Merge-Patch nur Geändertes enthält und
/// sich bei `rev_conflict` auf den neuen Gerätestand übertragen („erneut anwenden“) lässt.
nonisolated enum SettingsChange: Sendable, Equatable {
    case deviceName(String)
    case threshold(Metric, min: PatchValue<Double>, max: PatchValue<Double>)
    case maxSingleMl(Double)
    case maxPerHourMl(Double)
    case minIntervalS(Int)
    case requireCirculation(Bool)
    case circulationSchedules([CirculationSchedule])
    case dosingSchedules([DosingSchedule])
}

nonisolated struct SettingsIssue: Sendable, Equatable, Identifiable {
    var id: String { field }
    var field: String
    var text: String
}

nonisolated enum SettingsRules {
    static let maxScheduleRows = 8
    /// Untergrenze einer Dosierung (API.md Abschnitt 6, Entscheidung Noah 2026-12-14).
    static let minVolumeMl = 0.1
    static let defaultCalibrationSteps = 2000

    private static let locale = Locale(identifier: "de_DE")

    // MARK: Diff und Patch

    /// Unterschiede zwischen Basisstand (letzter Stand vom Gerät) und Entwurf. `steps_per_ml` fehlt absichtlich:
    /// Es wird nur über die Kalibrierung geändert (eigener `PUT`).
    static func changes(from base: DeviceSettings, to draft: DeviceSettings) -> [SettingsChange] {
        var result: [SettingsChange] = []

        let newName = draft.deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        if newName != base.deviceName { result.append(.deviceName(newName)) }

        for metric in Metric.allCases {
            let old = base.thresholds[metric] ?? Threshold()
            let new = draft.thresholds[metric] ?? Threshold()
            let lo = patchValue(old: old.min, new: new.min)
            let hi = patchValue(old: old.max, new: new.max)
            if lo != .unchanged || hi != .unchanged { result.append(.threshold(metric, min: lo, max: hi)) }
        }

        if draft.dosing.maxSingleMl != base.dosing.maxSingleMl { result.append(.maxSingleMl(draft.dosing.maxSingleMl)) }
        if draft.dosing.maxPerHourMl != base.dosing.maxPerHourMl { result.append(.maxPerHourMl(draft.dosing.maxPerHourMl)) }
        if draft.dosing.minIntervalS != base.dosing.minIntervalS { result.append(.minIntervalS(draft.dosing.minIntervalS)) }
        if draft.dosing.requireCirculation != base.dosing.requireCirculation {
            result.append(.requireCirculation(draft.dosing.requireCirculation))
        }
        if draft.schedules.circulation != base.schedules.circulation { result.append(.circulationSchedules(draft.schedules.circulation)) }
        if draft.schedules.dosing != base.schedules.dosing { result.append(.dosingSchedules(draft.schedules.dosing)) }
        return result
    }

    private static func patchValue(old: Double?, new: Double?) -> PatchValue<Double> {
        if old == new { return .unchanged }
        if let new { return .set(new) }
        return .clear
    }

    /// Merge-Patch (RFC 7396) für `PUT /settings`: nur die geänderten Felder plus `settings_rev`.
    static func patch(_ changes: [SettingsChange], settingsRev: Int) throws -> SettingsPatch {
        var patch = SettingsPatch(settingsRev: settingsRev)
        for change in changes {
            switch change {
            case .deviceName(let name): patch.setDeviceName(name)
            case .threshold(let metric, let lo, let hi): patch.setThreshold(metric, min: lo, max: hi)
            case .maxSingleMl(let v): patch.set(["dosing", "max_single_ml"], to: .number(v))
            case .maxPerHourMl(let v): patch.set(["dosing", "max_per_hour_ml"], to: .number(v))
            case .minIntervalS(let v): patch.set(["dosing", "min_interval_s"], to: .number(Double(v)))
            case .requireCirculation(let v): patch.set(["dosing", "require_circulation"], to: .bool(v))
            case .circulationSchedules(let list): try patch.replaceCirculationSchedules(list)
            case .dosingSchedules(let list): try patch.replaceDosingSchedules(list)
            }
        }
        return patch
    }

    /// Überträgt Änderungen auf einen (neueren) Gerätestand: alles, was ich nicht geändert habe, kommt vom Gerät.
    static func apply(_ changes: [SettingsChange], to settings: DeviceSettings) -> DeviceSettings {
        var s = settings
        for change in changes {
            switch change {
            case .deviceName(let name): s.deviceName = name
            case .threshold(let metric, let lo, let hi):
                var t = s.thresholds[metric] ?? Threshold()
                switch lo { case .set(let v): t.min = v; case .clear: t.min = nil; case .unchanged: break }
                switch hi { case .set(let v): t.max = v; case .clear: t.max = nil; case .unchanged: break }
                s.thresholds[metric] = t
            case .maxSingleMl(let v): s.dosing.maxSingleMl = v
            case .maxPerHourMl(let v): s.dosing.maxPerHourMl = v
            case .minIntervalS(let v): s.dosing.minIntervalS = v
            case .requireCirculation(let v): s.dosing.requireCirculation = v
            case .circulationSchedules(let list): s.schedules.circulation = list
            case .dosingSchedules(let list): s.schedules.dosing = list
            }
        }
        return s
    }

    /// Kurzbeschreibung für den Konflikt; nennt Messwerte so wie die Seite, auf der man sie einstellt.
    static func summary(_ change: SettingsChange, developer: Bool) -> String {
        switch change {
        case .deviceName(let name): "Name „\(name)“"
        case .threshold(let metric, _, _): developer ? "Grenzwerte \(metric.title)" : "Grenzen \(HomeRules.title(for: metric))"
        case .maxSingleMl: "Höchstmenge je Dosierung"
        case .maxPerHourMl: "Höchstmenge je Stunde"
        case .minIntervalS: "Mindestabstand der Dosierungen"
        case .requireCirculation: "Dosierung nur bei laufender Pumpe"
        case .circulationSchedules: "Zeitplan Tauchpumpe"
        case .dosingSchedules: "Zeitplan Dosierung"
        }
    }

    // MARK: Eingabeprüfung (Hinweise, die Firmware prüft verbindlich)

    static func issues(in s: DeviceSettings) -> [SettingsIssue] {
        var list: [SettingsIssue] = []
        func add(_ field: String, _ text: String) { list.append(SettingsIssue(field: field, text: text)) }

        if s.deviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { add("device_name", "Der Name darf nicht leer sein.") }
        for metric in Metric.allCases {
            if let t = s.thresholds[metric], let lo = t.min, let hi = t.max, lo > hi {
                add("thresholds.\(metric.rawValue)", "\(metric.title): Minimum ist größer als Maximum.")
            }
        }
        let limits = s.hardLimits
        if s.dosing.maxSingleMl <= 0 || s.dosing.maxSingleMl > limits.maxSingleMl {
            add("dosing.max_single_ml", "Höchstmenge je Dosierung: größer 0 und höchstens \(number(limits.maxSingleMl)) ml.")
        }
        if s.dosing.maxPerHourMl <= 0 || s.dosing.maxPerHourMl > limits.maxPerHourMl {
            add("dosing.max_per_hour_ml", "Höchstmenge je Stunde: größer 0 und höchstens \(number(limits.maxPerHourMl)) ml.")
        }
        if s.dosing.minIntervalS < 0 { add("dosing.min_interval_s", "Der Mindestabstand darf nicht negativ sein.") }
        if s.schedules.circulation.count > maxScheduleRows { add("schedules.circulation", "Höchstens \(maxScheduleRows) Einträge im Zeitplan der Tauchpumpe.") }
        if s.schedules.circulation.contains(where: { $0.startLocal == $0.endLocal }) {
            add("schedules.circulation.time", "Zeitplan Tauchpumpe: „Von“ und „Bis“ dürfen nicht gleich sein.")
        }
        if s.schedules.circulation.contains(where: { ($0.cycle?.onS ?? 1) <= 0 || ($0.cycle?.offS ?? 1) <= 0 }) {
            add("schedules.circulation.cycle", "Pumpenzyklus: „an“ und „aus“ brauchen mehr als 0 Sekunden.")
        }
        if s.schedules.dosing.count > maxScheduleRows { add("schedules.dosing", "Höchstens \(maxScheduleRows) Einträge im Zeitplan der Dosierung.") }
        let maxVolume = min(s.dosing.maxSingleMl, limits.maxSingleMl)
        if s.schedules.dosing.contains(where: { $0.volumeMl < minVolumeMl || $0.volumeMl > maxVolume }) {
            add("schedules.dosing.volume", "Menge im Dosierzeitplan: \(number(minVolumeMl)) bis \(number(maxVolume)) ml.")
        }
        return list
    }

    /// Hinweis ohne Sperre: Mit diesem Plan bekommen die Pflanzen nie Wasser.
    static func circulationWarning(_ rows: [CirculationSchedule]) -> String? {
        let runs = rows.contains { $0.enabled && !Set($0.days).subtracting([.unknown]).isEmpty && $0.startLocal != $0.endLocal }
        return runs ? nil : "Die Pumpe läuft nach diesem Plan nie."
    }

    /// „15 min an, 75 min aus“; `nil` = Dauerbetrieb im Zeitfenster.
    static func cycleSummary(_ cycle: CirculationCycle?) -> String? {
        guard let cycle else { return nil }
        func duration(_ s: Int) -> String { s % 60 == 0 ? "\(s / 60) min" : "\(s) s" }
        return "\(duration(cycle.onS)) an, \(duration(cycle.offS)) aus"
    }

    /// Eingabe eines Grenzwerts. Komma und Punkt sind Dezimalzeichen, Tausendertrennzeichen gibt es nicht.
    enum LimitInput: Equatable {
        case empty
        case value(Double)
        case invalid
    }

    static func parseLimit(_ text: String) -> LimitInput {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        if cleaned.isEmpty { return .empty }
        guard let value = Double(cleaned), value.isFinite else { return .invalid }
        return .value(value)
    }

    /// Text im Eingabefeld: ohne Tausenderpunkt, sonst läse `parseLimit` „10.000“ als 10.
    static func limitText(_ value: Double?) -> String {
        value?.formatted(.number.precision(.fractionLength(0...3)).grouping(.never).locale(locale)) ?? ""
    }

    /// Hinweis unter dem Feld: unlesbar (bisheriger Wert bleibt, Sichern gesperrt) oder ungewöhnlich (nur Hinweis).
    static func limitHint(_ input: LimitInput, metric: Metric) -> String? {
        switch input {
        case .empty: return nil
        case .invalid: return "Keine Zahl. So lässt sich nicht sichern."
        case .value(let v):
            let range = ThresholdRules.range(for: metric)
            if range.contains(v) { return nil }
            return "Ungewöhnlich: üblich sind \(number(range.lowerBound)) bis \(number(range.upperBound)). Bitte prüfen."
        }
    }

    /// Fehlertext beim Sichern: `germanMessage`, bei `validation_failed` im Entwicklermodus mit betroffenem Feld.
    static func message(for error: DeviceError, developer: Bool) -> String {
        var text = error.germanMessage
        if developer, error.code == "validation_failed", case .api(_, let body) = error {
            if let field = body.error.details?["field"]?.string { text += " (Feld: \(field))" }
            if let detail = body.error.message, !detail.isEmpty { text += " \(detail)" }
        }
        return text
    }

    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
    }

    // MARK: Zeitpläne

    /// „HH:mm“ → Minuten seit Mitternacht (`nil` bei ungültigem Format).
    static func minutes(of time: String) -> Int? {
        let parts = time.split(separator: ":")
        guard parts.count == 2, parts[0].count == 2, parts[1].count == 2,
              let h = Int(parts[0]), let m = Int(parts[1]), (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        return h * 60 + m
    }

    static func timeString(minutes: Int) -> String {
        let m = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    /// Datum für den `DatePicker` (UTC-Kalender, damit die Uhrzeit nicht von der Zeitzone des Telefons verschoben wird).
    static func date(fromTime time: String) -> Date {
        Date(timeIntervalSince1970: TimeInterval((minutes(of: time) ?? 0) * 60))
    }

    static func time(from date: Date) -> String {
        timeString(minutes: Int((date.timeIntervalSince1970 / 60).rounded()))
    }

    static func shortName(_ day: Weekday) -> String {
        switch day {
        case .mon: "Mo"
        case .tue: "Di"
        case .wed: "Mi"
        case .thu: "Do"
        case .fri: "Fr"
        case .sat: "Sa"
        case .sun: "So"
        case .unknown: "?"
        }
    }

    static func daysSummary(_ days: [Weekday]) -> String {
        let set = Set(days).subtracting([.unknown])
        if set.isEmpty { return "Kein Tag" }
        if set.count == 7 { return "Täglich" }
        return Weekday.week.filter(set.contains).map(shortName).joined(separator: ", ")
    }

    /// Kleinste freie ID `<prefix><n>` (IDs vergibt die App, eindeutig im Gerät, API.md Abschnitt 8).
    static func nextID(prefix: String, existing: [String]) -> String {
        var n = 1
        while existing.contains("\(prefix)\(n)") { n += 1 }
        return "\(prefix)\(n)"
    }

    static func newCirculationSchedule(existing: [CirculationSchedule]) -> CirculationSchedule {
        CirculationSchedule(id: nextID(prefix: "c", existing: existing.map(\.id)), enabled: true,
                            days: Weekday.week, startLocal: "06:00", endLocal: "22:00")
    }

    static func newDosingSchedule(existing: [DosingSchedule], volumeMl: Double) -> DosingSchedule {
        DosingSchedule(id: nextID(prefix: "d", existing: existing.map(\.id)), enabled: true,
                       days: [.mon, .wed, .fri], timeLocal: "08:00", volumeMl: volumeMl)
    }

    // MARK: Kalibrierung der Dosierpumpe (API.md Abschnitt 8)

    /// Vorschlag für den Kalibrierlauf: 2000 Schritte, höchstens `hard_limits.max_calibration_steps`.
    static func defaultSteps(_ hard: HardLimits?) -> Int {
        guard let hard else { return defaultCalibrationSteps }
        return max(1, min(defaultCalibrationSteps, hard.maxCalibrationSteps))
    }

    /// $\text{steps\_per\_ml} = \text{steps} / V_{\text{gemessen}}$, auf 0,1 gerundet. `nil` bei unbrauchbarer Messung.
    static func stepsPerMl(steps: Int, measuredMl: Double) -> Double? {
        guard steps > 0, measuredMl > 0, measuredMl.isFinite else { return nil }
        let value = (Double(steps) / measuredMl * 10).rounded() / 10
        return value > 0 ? value : nil
    }

    /// Menge, die der Lauf mit dem bisherigen Wert fördern sollte (zum Vergleichen mit der Messung).
    static func expectedMl(steps: Int, stepsPerMl: Double) -> Double? {
        stepsPerMl > 0 ? Double(steps) / stepsPerMl : nil
    }

    /// Eingabe wie „1,43“ oder „1.43“ (Komma und Punkt erlaubt) → Zahl größer 0.
    static func parseMl(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(cleaned), value > 0, value.isFinite else { return nil }
        return value
    }

    // MARK: Dünger und Werkseinstellung (Schritt 14b)

    /// Ein Schritt = 10 ms Laufzeit (RESTPLAN Entscheidung 1, `API.md`).
    static let secondsPerStep = 0.01
    static let defaultFertilizerName = "Herbs-Dünger"
    static let maxFertilizerNameLength = 40
    /// Grobe Plausibilitätsgrenzen der Förderrate in ml/s (Rechnung für eine kleine DC-Pumpe um 0,7 ml/s, nicht gemessen).
    static let plausibleRateMlPerS = 0.1...3.0

    /// Was die App über den Dünger anzeigt. `none` = älteres Gerät oder unbekannte Quelle: dann weder „Werk“ noch „Eigener Dünger“.
    enum FertilizerState: Equatable {
        case none
        case factory(name: String)
        case user(name: String)
    }

    static func fertilizerState(_ dosing: DosingSettings) -> FertilizerState {
        let trimmed = dosing.fertilizerName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch dosing.calibrationSource {
        case .factory?: return .factory(name: trimmed.isEmpty ? defaultFertilizerName : trimmed)
        case .user?: return .user(name: trimmed.isEmpty ? "Eigener Dünger" : trimmed)
        default: return .none
        }
    }

    /// „Zurück auf Werk“ gibt es nur mit Werkswert (> 0) und nur, wenn gerade nicht schon die Werkseinstellung gilt.
    static func canResetToFactory(_ dosing: DosingSettings) -> Bool {
        guard let factory = dosing.factoryStepsPerMl, factory > 0 else { return false }
        if case .user = fertilizerState(dosing) { return true }
        return false
    }

    /// Laufzeit des Kalibrierlaufs in Sekunden (Schritte × 10 ms).
    static func runSeconds(steps: Int) -> Double { Double(steps) * secondsPerStep }

    /// Name für den Patch: gekürzt auf 40 Zeichen, leer → `nil`.
    static func cleanedFertilizerName(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxFertilizerNameLength))
    }

    /// Hinweis, wenn die gemessene Menge zur Laufzeit nicht passt (zu wenig: Schlauch nicht gefüllt; zu viel: Einheit).
    static func measurementWarning(steps: Int, measuredMl: Double) -> String? {
        let seconds = runSeconds(steps: steps)
        guard seconds > 0, measuredMl > 0 else { return nil }
        let rate = measuredMl / seconds
        guard !plausibleRateMlPerS.contains(rate) else { return nil }
        return rate < plausibleRateMlPerS.lowerBound
            ? "Das ist sehr wenig für \(number(seconds)) s Laufzeit. Ist der Schlauch gefüllt und die Menge in ml gemessen?"
            : "Das ist sehr viel für \(number(seconds)) s Laufzeit. Bitte die Einheit (ml) und die Messung prüfen."
    }

    /// Hinweis, wenn der neue Wert um mehr als den Faktor 2 vom bisherigen abweicht (Messfehler, falsche Einheit).
    static func calibrationWarning(new: Double, old: Double) -> String? {
        guard old > 0 else { return nil }
        let ratio = new / old
        guard ratio > 2 || ratio < 0.5 else { return nil }
        return "Der neue Wert (\(number(new)) Schritte/ml) weicht stark vom bisherigen (\(number(old))) ab. Bitte Messung prüfen."
    }
}
