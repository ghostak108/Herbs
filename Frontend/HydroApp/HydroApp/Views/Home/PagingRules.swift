import CoreGraphics

/// Reine Zielberechnung für das Einrasten der Startseite (Bühne = y 0, Werte = y `pageHeight`), ohne SwiftUI und damit testbar
/// (`Frontend/Tests/run-paging-tests.sh`). iOS: `StageScroller` (UIKit-Delegate `scrollViewWillEndDragging` + Sicherheitsnetz `restCorrection`),
/// macOS: `StagePaging` in `HomeView.swift`. Beide rufen nur diese Funktionen auf; es gibt keinen zweiten Einrast-Mechanismus.
/// Ruhe-Invariante: Nach jeder Bewegung liegt die Position nie in `(tolerance, pageHeight - tolerance)`.
enum PagingRules {
    /// Ab diesem Anteil der Seitenhöhe (in Wischrichtung) gilt ein langsames Loslassen als „zur anderen Seite“.
    static let stageThreshold: CGFloat = 0.18
    static let valuesThreshold: CGFloat = 0.82
    /// Toleranz, innerhalb der eine Position als „auf der Werte-Seite“ bzw. „in Ruhe auf einer Seite“ gilt (Überschwingen der Animation).
    static let tolerance: CGFloat = 8

    /// Ziel beim Loslassen. `nil` = frei scrollen (tiefer in den Werten bleibt das System-Ziel).
    /// - start: Position, als der Finger losließ; proposed: vom System vorgeschlagenes Ziel; velocity: > 0 heißt Richtung Werte.
    static func target(start: CGFloat, proposed: CGFloat, velocity: CGFloat, pageHeight: CGFloat) -> CGFloat? {
        guard pageHeight > 0 else { return nil }
        let onValues = start >= pageHeight - tolerance
        if onValues && proposed >= pageHeight { return nil }
        let toValues: Bool
        if onValues {
            // Aus den Werten: nur ein klares Überschreiten der Kante führt zur Bühne, ein kurzer Flick nicht.
            toValues = proposed > pageHeight * valuesThreshold
        } else if abs(velocity) > 0.05 {
            toValues = velocity > 0
        } else {
            toValues = proposed > pageHeight * (start < pageHeight / 2 ? stageThreshold : valuesThreshold)
        }
        return toValues ? pageHeight : 0
    }

    /// Ruhelage, die ein Knopf direkt ansteuert (ohne Wisch): exakt Bühne (0) oder Werte (`pageHeight`). Damit gilt die Ruhe-Invariante auch hier.
    static func restOffset(toValues: Bool, pageHeight: CGFloat) -> CGFloat { toValues ? max(pageHeight, 0) : 0 }

    /// Korrektur, wenn die Bewegung in Ruhe zwischen den Seiten endet (z. B. Finger unterbricht die Animation):
    /// Ziel = nähere Seite, `nil` = nichts zu tun (auf einer Seite, in den Werten oder im Gummiband oben).
    static func restCorrection(offset: CGFloat, pageHeight: CGFloat) -> CGFloat? {
        guard pageHeight > 0, offset > tolerance / 2, offset < pageHeight - tolerance else { return nil }
        return offset < pageHeight / 2 ? 0 : pageHeight
    }
}
