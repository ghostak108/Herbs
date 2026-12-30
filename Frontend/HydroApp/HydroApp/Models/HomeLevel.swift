import Foundation

/// Stufe für die einfache Ansicht. Reihenfolge = Dringlichkeit; `unknown` gilt als „nachsehen“.
/// `settling`: Etwas ruht gerade, geht aber von selbst weiter (z. B. Tagesmenge erreicht). Nichts zu tun, aber auch nicht „alles gut“.
/// Steht als Zahl im Schnappschuss des Widgets: neue Stufen hinten anfügen.
nonisolated enum HomeLevel: Int, Codable, Sendable, Comparable, Hashable {
    case good, notice, action, unknown, settling

    static func < (a: HomeLevel, b: HomeLevel) -> Bool { a.rank < b.rank }

    /// good < settling < unknown < notice < action: ein unbekannter Zustand ist weniger dringend als eine Warnung.
    private var rank: Int {
        switch self {
        case .good: 0
        case .settling: 1
        case .unknown: 2
        case .notice: 3
        case .action: 4
        }
    }
}
