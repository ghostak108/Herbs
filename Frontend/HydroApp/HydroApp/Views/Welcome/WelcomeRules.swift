import Foundation

// Texte und Merker des Willkommensbildschirms (nur Foundation, testbar ohne UI).
// Die Seiten nennen nur Funktionen, die es gibt; spätere Schritte (M2, M4, 15b) ergänzen sie.

nonisolated struct WelcomePage: Sendable, Equatable {
    let symbol: String
    let title: String
    let text: String
}

nonisolated enum WelcomeRules {
    /// `@AppStorage`-Merker: `true`, sobald die Einführung durchlaufen oder übersprungen wurde.
    static let seenKey = "welcomeSeen"

    static let tagline = "Konfiguriere hier dein persönliches Gewächshaus"

    /// AGB-Zeile der Titelseite: bleibt `nil`, bis Noah den Text liefert (nichts erfinden).
    static let termsLine: String? = nil

    /// Vier Funktionsseiten nach der Titelseite (Entwurf, zur Freigabe durch Noah).
    static let pages: [WelcomePage] = [
        WelcomePage(symbol: "leaf", title: "Alles im Blick",
                    text: "Sieh auf einen Blick, wie es deinen Kräutern geht: Wasserstand, Nährstoffe und Wassertemperatur."),
        WelcomePage(symbol: "sparkles", title: "Läuft von selbst",
                    text: "Die Wasserpumpe läuft in Zyklen, Herbs‑Dünger kommt automatisch und der pH-Wächter passt auf. Du musst nichts drücken."),
        WelcomePage(symbol: "chart.xyaxis.line", title: "Verlauf und Meldungen",
                    text: "Kurven zeigen dir, wie sich alles entwickelt. Meldungen findest du hier in der App."),
        WelcomePage(symbol: "wifi", title: "Los geht’s",
                    text: "Verbinde Herbs mit deinem Gerät und fang an."),
    ]

    /// Seitenzahl inklusive Titelseite (Index 0).
    static var pageCount: Int { pages.count + 1 }

    /// Seite `index` (1...4) der Funktionsseiten; die Titelseite hat keinen Eintrag.
    static func page(at index: Int) -> WelcomePage? { pages.indices.contains(index - 1) ? pages[index - 1] : nil }

    static func isLast(_ index: Int) -> Bool { index >= pageCount - 1 }

    /// Nächster Index, nie über die letzte Seite hinaus und nie unter die Titelseite.
    static func clamped(_ index: Int) -> Int { min(max(index, 0), pageCount - 1) }
}
