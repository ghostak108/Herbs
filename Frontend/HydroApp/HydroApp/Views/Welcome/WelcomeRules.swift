import Foundation

// Texte und Merker des Willkommensbildschirms (nur Foundation, testbar ohne UI).
// Seit N3 ist Willkommen nur noch die Titelseite; die Einführung übernimmt die Einrichtung (`SetupRules`).

nonisolated enum WelcomeRules {
    /// `@AppStorage`-Merker: `true`, sobald Willkommen durchlaufen oder übersprungen wurde.
    static let seenKey = "welcomeSeen"

    static let tagline = "Konfiguriere hier dein persönliches Gewächshaus"

    /// AGB-Zeile der Titelseite: bleibt `nil`, bis Noah den Text liefert (nichts erfinden).
    static let termsLine: String? = nil
}
