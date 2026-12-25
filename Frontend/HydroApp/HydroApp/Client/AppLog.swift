import Foundation
import OSLog

/// Protokoll der App im Systemprotokoll (Konsole-App, Teilsystem `AppLog.subsystem`). Bleibt auf dem Gerät.
///
/// Texte sind `StaticString`: Der Übersetzer lässt nur Wörter zu, die im Quelltext stehen. Token, PIN, Adresse, Gerätename und
/// Fehlertexte vom Gerät oder System können so nicht hineingeraten. Dazu nur Zahlen: HTTP-Status und Dauer.
/// Prüfung: `run-log-tests.sh`, kein `Logger` und kein `print` außerhalb dieser Datei: `run-layout-rules.sh`.
nonisolated enum AppLog {
    static let subsystem = "de.noahsaenger.hydroapp"

    enum Area: String, CaseIterable {
        case start = "Start", connection = "Verbindung", control = "Steuerung"
    }

    private static let start = Logger(subsystem: subsystem, category: Area.start.rawValue)
    private static let connection = Logger(subsystem: subsystem, category: Area.connection.rawValue)
    private static let control = Logger(subsystem: subsystem, category: Area.control.rawValue)

    private static func logger(_ area: Area) -> Logger {
        switch area {
        case .start: start
        case .connection: connection
        case .control: control
        }
    }

    /// Etwas ist passiert. `since`: Beginn, daraus wird die Dauer.
    static func note(_ area: Area, _ text: StaticString, since begin: ContinuousClock.Instant? = nil) {
        logger(area).notice("\(line(text, nil, begin), privacy: .public)")
    }

    /// Etwas ging schief: Vorgang, Art des Fehlers und HTTP-Status, nie der Fehlertext.
    static func problem(_ area: Area, _ text: StaticString, _ error: any Error, since begin: ContinuousClock.Instant? = nil) {
        logger(area).error("\(line(text, error, begin), privacy: .public)")
    }

    private static func line(_ text: StaticString, _ error: (any Error)?, _ begin: ContinuousClock.Instant?) -> String {
        var parts = [text.description]
        if let error { parts.append(word(for: error).description) }
        if let status = (error as? DeviceError)?.status { parts.append("HTTP \(status)") }
        if let begin { parts.append("\(Int(begin.duration(to: .now) / .milliseconds(1))) ms") }
        return parts.joined(separator: " · ")
    }

    /// Fehlercodes aus API.md Abschnitt 9. Was das Gerät sonst als Code schickt, ist fremder Text und bleibt draußen.
    private static let knownCodes: [StaticString] = [
        "bad_request", "invalid_range", "invalid_field", "unauthorized", "invalid_pin", "not_found", "rev_conflict", "dosing_busy",
        "dosing_too_soon", "dosing_limit_reached", "not_calibrated", "circulation_off", "dry_run_protection", "validation_failed",
        "volume_out_of_range", "too_many_attempts", "internal_error", "busy", "sd_unavailable", "time_not_set",
    ]

    /// Art des Fehlers als festes Wort.
    static func word(for error: any Error) -> StaticString {
        if error is CancellationError { return "abgebrochen" }
        switch error as? DeviceError {
        case .timeout: return "Zeitüberschreitung"
        case .disconnected: return "nicht erreichbar"
        case .transport: return "Netzwerkfehler"
        case .decoding: return "Antwort unlesbar"
        case .api(_, let body): return knownCodes.first { $0.description == body.error.code } ?? "unbekannter Fehlercode"
        case nil: return "unbekannter Fehler"
        }
    }
}
