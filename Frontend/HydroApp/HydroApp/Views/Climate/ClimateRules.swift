import Foundation

// Klartext für die Klimaautomatik (API v1.4), ohne UI. Die Oberfläche folgt in Schritt M2.
// Keine Regelzahlen: Schwellen und Zyklusänderung legt Noah mit der Firmware fest.

nonisolated enum ClimateRules {
    /// Ältere Geräte ohne `climate`: wie „aus, kein Klimasensor“.
    static let missing = ClimateState(state: .off, reason: .sensorMissing, effect: ClimateEffect.none)

    static func resolved(_ state: ClimateState?) -> ClimateState { state ?? missing }

    static func title(_ state: ClimateState?) -> String {
        switch resolved(state).state {
        case .off: "Klima aus"
        case .idle: "Klima in Ordnung"
        case .adjusting: "Klima wird angepasst"
        case .blocked: "Klima pausiert"
        case .unknown: "Klima"
        }
    }

    /// Alltagssatz zum Grund; unbekannte Schlüssel (neuere Firmware) werden generisch gezeigt.
    static func reasonText(_ state: ClimateState?) -> String? {
        guard let reason = resolved(state).reason else { return nil }
        switch reason {
        case .sensorMissing: return "Kein Klimasensor gefunden."
        case .disabled: return "Die Klimaautomatik ist ausgeschaltet."
        case .tooWarm: return "Es ist zu warm."
        case .tooCold: return "Es ist zu kalt."
        case .tooHumid: return "Die Luft ist zu feucht."
        case .tooDry: return "Die Luft ist zu trocken."
        case .dryRunProtection: return "Zu wenig Wasser im Tank."
        case .failsafe: return "Das Gerät läuft im Sicherheitsmodus."
        case .unknown: return "Aus einem anderen Grund."
        }
    }

    static func effectText(_ state: ClimateState?) -> String? {
        switch resolved(state).effect {
        case .pumpCycleShortened: "Die Pumpe läuft kürzer."
        case .pumpCycleExtended: "Die Pumpe läuft länger."
        case .unknown: "Die Anlage passt sich an."
        case .some(.none), nil: nil
        }
    }

    /// Anzeige nur bei vorhandenem Sensor: fehlender Status oder `not_installed` blendet aus; `error` und `missing` bleiben sichtbar (Ausfall).
    static func isShown(_ status: SensorStatus?) -> Bool {
        guard let status else { return false }
        return status != .notInstalled
    }
}
