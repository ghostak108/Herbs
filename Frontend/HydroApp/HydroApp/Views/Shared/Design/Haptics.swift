import SwiftUI

/// Alle haptischen Rückmeldungen der App (C42). Nur diese Datei ruft `sensoryFeedback` auf (Test: `run-layout-rules.sh`),
/// damit der Schalter „Haptik“ überall gilt.
enum HerbsHaptic {
    /// Ein Wert hat gewechselt (Tab, Zeitraum, Tag, Raststufe, Schritt).
    case selection
    /// Berührung der Pflanze.
    case touch
    /// Ergebnis einer Aktion.
    case success, failure

    /// Schlüssel für `@AppStorage`, ab Werk an. Gilt nur für die App, nicht für die Haptik von iOS (z. B. Schalter).
    static let storageKey = "hapticsEnabled"

    fileprivate var feedback: SensoryFeedback {
        switch self {
        case .selection: .selection
        case .touch: .impact(weight: .light)
        case .success: .success
        case .failure: .error
        }
    }
}

private struct HapticModifier<T: Equatable>: ViewModifier {
    let trigger: T
    let kind: (_ old: T, _ new: T) -> HerbsHaptic?
    @AppStorage(HerbsHaptic.storageKey) private var enabled = true

    func body(content: Content) -> some View {
        content.sensoryFeedback(trigger: trigger) { old, new in enabled ? kind(old, new)?.feedback : nil }
    }
}

extension View {
    /// Haptik bei Änderung von `trigger`; `kind` bestimmt aus altem und neuem Wert die Art (`nil` = keine).
    func haptic<T: Equatable>(on trigger: T, _ kind: @escaping (_ old: T, _ new: T) -> HerbsHaptic?) -> some View {
        modifier(HapticModifier(trigger: trigger, kind: kind))
    }

    /// Kurzform für den Wertwechsel.
    func hapticOnChange<T: Equatable>(_ trigger: T) -> some View { haptic(on: trigger) { _, _ in .selection } }
}
