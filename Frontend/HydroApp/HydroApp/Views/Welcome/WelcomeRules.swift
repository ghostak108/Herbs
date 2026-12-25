import Foundation

// Texte und Merker des Willkommensbildschirms (nur Foundation, testbar ohne UI).
// Seit N3 ist Willkommen nur noch die Titelseite; die Einführung übernimmt die Einrichtung (`SetupRules`).

nonisolated enum WelcomeRules {
    /// `@AppStorage`-Merker: `true`, sobald Willkommen durchlaufen oder übersprungen wurde.
    static let seenKey = "welcomeSeen"

    static let tagline = "Dein Kräutergarten für die Küche"

    /// AGB-Zeile der Titelseite: bleibt `nil`, bis Noah den Text liefert (nichts erfinden).
    static let termsLine: String? = nil

    /// Radius, mit dem ein Kreis um `origin` die ganze Fläche deckt: Abstand zur entferntesten Ecke.
    static func revealRadius(from origin: CGPoint, in size: CGSize) -> CGFloat {
        hypot(max(abs(origin.x), abs(size.width - origin.x)), max(abs(origin.y), abs(size.height - origin.y)))
    }
}
