import Foundation

// Fehlerformat (API.md Abschnitt 9). Die App wertet nur `code` aus und übersetzt selbst ins Deutsche.

nonisolated struct APIErrorDetail: Codable, Sendable, Equatable {
    var code: String
    var message: String?
    var details: [String: JSONValue]?
}

/// Body jeder Fehlerantwort. `settings` ist ein Vorschlag für `409 rev_conflict`
/// (API.md sagt nur „Body enthält die aktuellen Einstellungen“), siehe Fixtures/README.md.
nonisolated struct APIErrorBody: Codable, Sendable, Equatable {
    var error: APIErrorDetail
    var settings: DeviceSettings?
}

nonisolated enum DeviceError: Error, Sendable, Equatable {
    /// HTTP-Fehler mit Fehlerbody vom Gerät.
    case api(status: Int, body: APIErrorBody)
    case timeout
    case disconnected
    case transport(String)
    case decoding(String)

    static func api(_ status: Int, _ code: String, message: String? = nil,
                    details: [String: JSONValue]? = nil, settings: DeviceSettings? = nil) -> DeviceError {
        .api(status: status, body: APIErrorBody(error: APIErrorDetail(code: code, message: message, details: details), settings: settings))
    }

    /// Maschinenlesbarer Code, falls vom Gerät geliefert.
    var code: String? {
        if case .api(_, let body) = self { body.error.code } else { nil }
    }

    var status: Int? {
        if case .api(let status, _) = self { status } else { nil }
    }

    /// Etwas hat geantwortet, nur nicht brauchbar (HTTP-Fehler oder unlesbar). `false`: keine Antwort.
    var gotResponse: Bool {
        switch self {
        case .api, .decoding: true
        case .timeout, .disconnected, .transport: false
        }
    }

    /// Aktuelle Einstellungen aus einem `rev_conflict`.
    var conflictSettings: DeviceSettings? {
        if case .api(_, let body) = self { body.settings } else { nil }
    }

    /// Mit technischer Ursache, nur für den Entwicklermodus.
    var technicalMessage: String {
        if case .decoding(let text) = self { "\(germanMessage) (\(text))" } else { germanMessage }
    }

    /// Deutscher Text für die Oberfläche. Unbekannte Codes: HTTP-Status und Code anzeigen.
    var germanMessage: String {
        switch self {
        case .timeout: return "Dein Herbs antwortet nicht."
        case .disconnected: return "Keine Verbindung zum Gerät."
        case .transport(let text): return "Verbindungsfehler: \(text)"
        case .decoding: return "Dein Herbs schickt gerade keine lesbaren Werte."
        case .api(let status, let body):
            let code = body.error.code
            switch code {
            case "bad_request": return "Ungültige Anfrage."
            case "invalid_range": return "Ungültiger Zeitraum."
            case "invalid_field": return "Unbekannte Messgröße."
            case "unauthorized": return "Nicht gekoppelt oder Zugang abgelaufen."
            case "invalid_pin": return "Falsche PIN."
            case "not_found": return "Nicht gefunden."
            case "rev_conflict": return "Die Einstellungen wurden zwischenzeitlich am Gerät geändert."
            case "dosing_busy": return "Es läuft bereits eine Dosierung."
            case "dosing_too_soon": return "Zu kurz nach der letzten Dosierung."
            case "dosing_limit_reached": return body.error.details?["window"]?.string == "day" ? "Tageslimit für die Dosierung erreicht." : "Stundenlimit für die Dosierung erreicht."
            case "not_calibrated": return "Die Düngerpumpe ist nicht kalibriert."
            case "circulation_off": return "Die Tauchpumpe ist aus; die Dosierung braucht laufende Umwälzung."
            case "dry_run_protection": return "Tank leer oder Wasserstand unklar: Trockenlaufschutz aktiv."
            case "validation_failed": return "Ungültige Eingabe."
            case "volume_out_of_range": return "Menge außerhalb des erlaubten Bereichs."
            case "too_many_attempts": return "Zu viele Fehlversuche. Bitte später erneut versuchen."
            case "internal_error": return "Interner Fehler im Gerät."
            case "busy": return "Das Gerät ist gerade beschäftigt."
            case "sd_unavailable": return "Die Speicherkarte ist nicht verfügbar."
            case "time_not_set": return "Die Gerätezeit ist nicht gesetzt."
            default: return "Fehler \(status) (\(code))."
            }
        }
    }
}
