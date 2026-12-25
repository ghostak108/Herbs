import Foundation

/// Darstellungsmodus der App. Ändert nur Anzeige und freigeschaltete Funktionen, nie die Logik oder
/// die Sicherheitsgrenzen (`hard_limits` gelten in der Firmware). Lokal gespeichert, Standard: `.standard`.
enum AppMode: String, CaseIterable, Identifiable {
    /// Einfache Ansicht für alle, ohne Fachbegriffe.
    case standard
    /// Alle Daten, Rohwerte und Diagnose für Technikfreunde.
    case developer

    var id: Self { self }

    /// Schlüssel für `@AppStorage`.
    static let storageKey = "appMode"
    /// Schlüssel für den einmaligen Hinweis beim ersten Einschalten.
    static let noticeShownKey = "developerNoticeShown"

    /// Gespeicherter Modus für Stellen ohne `@AppStorage` (Antippen einer Mitteilung). Nur lesen.
    static var stored: AppMode { UserDefaults.standard.string(forKey: storageKey).flatMap(AppMode.init) ?? .standard }

    var title: String {
        switch self {
        case .standard: "Standard"
        case .developer: "Entwicklermodus"
        }
    }
}
