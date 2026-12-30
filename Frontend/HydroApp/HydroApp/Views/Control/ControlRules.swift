import Foundation

/// Reine Hilfen für die Steuerung (nur Foundation, testbar ohne UI). Sätze der Karten: `ControlStatusRules`.
/// Wichtig: Das sind **Eingabehilfen** (Grenzen für Stepper, Texte). Die verbindlichen Prüfungen
/// (Menge, Stundenlimit, Mindestabstand, Kalibrierung, Trockenlauf) macht das Gerät (API.md Abschnitt 6).
nonisolated enum ControlRules {
    /// Untergrenze einer Dosierung (Entscheidung Noah, 2026-12-14).
    static let minVolumeMl = 0.1
    static let volumeStepMl = 0.1

    private static let locale = Locale(identifier: "de_DE")

    /// Höchstens eine Nachkommastelle, ganze Zahlen ohne Komma („5“, „2,5“).
    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
    }

    /// Obergrenze für das Mengenfeld: die kleinere von `max_single_ml` und `hard_limits.max_single_ml`.
    /// Ohne Einstellungen `nil` (dann ist keine Eingabe möglich).
    static func maxVolumeMl(_ settings: DeviceSettings?) -> Double? {
        guard let settings else { return nil }
        let value = min(settings.dosing.maxSingleMl, settings.hardLimits.maxSingleMl)
        return value >= minVolumeMl ? value : nil
    }

    /// Auf 0,1 ml runden und in [0,1 ; max] halten (Gleitkomma-Rauschen wie 0,30000000000000004 vermeiden).
    static func clamp(_ value: Double, max maxValue: Double) -> Double {
        let rounded = (value * 10).rounded() / 10
        return Swift.min(Swift.max(rounded, minVolumeMl), Swift.max(maxValue, minVolumeMl))
    }

    /// Keine Antwort auf eine Dosis: Sie kann trotzdem gegeben worden sein.
    static let unclearDose = "Unklar, ob die Dosis ankam. Tippe noch einmal auf „Dosieren“: Bei gleicher Menge wird nichts doppelt gegeben."
    /// Keine Antwort auf den Stopp.
    static let unconfirmedStop = "Der Stopp ist nicht bestätigt, die Düngerpumpe läuft vielleicht noch. Versuche es noch einmal, im Notfall zieh den Netzstecker."

    /// Wartezeit aus `details.retry_after_s` (z. B. bei `dosing_too_soon`).
    static func retryAfter(_ error: DeviceError) -> Int? {
        guard case .api(_, let body) = error, let value = body.error.details?["retry_after_s"]?.double else { return nil }
        return value.rounded(.up).clampedInt
    }

    /// Fehlertext für die Steuerung: `germanMessage` plus Angaben aus `details`, soweit vorhanden.
    static func message(for error: DeviceError) -> String {
        var text = error.germanMessage
        switch error.code {
        case "dosing_too_soon":
            if let wait = retryAfter(error) { text += " Noch \(wait) s warten." }
        case "volume_out_of_range":
            if case .api(_, let body) = error,
               let lo = body.error.details?["min"]?.double, let hi = body.error.details?["max"]?.double {
                text = "Menge muss zwischen \(number(lo)) und \(number(hi)) ml liegen."
            }
        case "dosing_limit_reached":
            if case .api(_, let body) = error,
               let limit = body.error.details?["limit_ml"]?.double, let used = body.error.details?["used_ml"]?.double {
                text += " (\(number(used)) von \(number(limit)) ml \(body.error.details?["window"]?.string == "day" ? "heute" : "in der letzten Stunde"))"
            }
        default: break
        }
        return text
    }
}
