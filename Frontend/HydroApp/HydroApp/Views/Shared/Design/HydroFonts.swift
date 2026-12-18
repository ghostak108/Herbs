import SwiftUI

/// Schriftstile. Alle basieren auf Dynamic-Type-Textstilen und wachsen damit bis zur größten Stufe mit;
/// `body` entspricht auf Standardgröße 17 pt.
extension Font {
    static let hydroHeadline = Font.system(.headline, design: .rounded)
    /// Fließtext (17 pt).
    static let hydroBody = Font.body
    /// Beschriftung von Knöpfen und Abzeichen.
    static let hydroLabel = Font.system(.callout, design: .rounded, weight: .semibold)
    static let hydroCaption = Font.footnote
}
