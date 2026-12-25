import Foundation

/// Wie sehr man den angezeigten Werten trauen darf. Einzige Quelle für die Frage „Sind die Daten frisch?“
/// (`AppState.dataStatus`): Nur bei `current` darf eine Ansicht „live“ oder „gut“ sagen.
nonisolated enum DataStatus: Sendable, Equatable, CaseIterable {
    /// Verbunden, letzter Zustand jünger als `AppState.staleAfter`.
    case current
    /// Rückkehr aus dem Hintergrund: Die Abfrage läuft, zu sehen ist noch der alte Stand.
    case updating
    /// Verbunden, aber seit `staleAfter` kam kein Zustand mehr.
    case outdated
    /// Das Gerät antwortet, sein Zustand ist aber nicht lesbar.
    case faulty
    /// Keine Verbindung.
    case offline

    /// Darf man Pumpe und Zeitplan bedienen? Das kurze Nachladen nach der Rückkehr zählt mit, sonst flackerten die Knöpfe (C63).
    var allowsSwitching: Bool { self == .current || self == .updating }
    /// Dosieren nur mit frischem Stand. „Stoppen“ fragt diese Regel nie: Anhalten muss immer gehen.
    var allowsDosing: Bool { self == .current }
}
