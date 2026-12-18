#if os(iOS)
import SwiftUI
import UIKit

/// Einheitlicher Seitentitel im Herbs-Stil (System-Serif, halbfett): groß oben (Größe wie `herbsHero`, damit „Einstellungen“ bei größter Schrift weniger abgeschnitten wird), klein in der Leiste beim Scrollen.
/// Gilt für alle Navigationsleisten (Pflege, Verlauf, Meldungen, Einstellungen, Unterseiten).
enum HerbsNavigationBar {
    static func apply() {
        // Ausgangsgröße bei Standardschrift; `UIFontMetrics` skaliert genau einmal (und begrenzt, damit „Einstellungen“ passt).
        func serif(_ style: UIFont.TextStyle, maxSize: CGFloat) -> UIFont {
            let base = UIFont.preferredFont(forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
            let descriptor = base.fontDescriptor.withDesign(.serif)?.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: UIFont.Weight.semibold]])
            return UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(descriptor: descriptor ?? base.fontDescriptor, size: 0), maximumPointSize: maxSize)
        }
        let ink = UIColor(HydroColors.ink)
        let appearance = UINavigationBarAppearance()
        appearance.largeTitleTextAttributes = [.font: serif(.title1, maxSize: 40), .foregroundColor: ink]
        appearance.titleTextAttributes = [.font: serif(.headline, maxSize: 28), .foregroundColor: ink]
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
    }
}
#endif
