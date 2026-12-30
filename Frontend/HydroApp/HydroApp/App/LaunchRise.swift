import SwiftUI

/// Aufrichten der Pflanze beim Start (C80). Ein gemeinsamer Merker für Bühne und „Keine Verbindung“: So spielt es einmal je Start,
/// egal welche der beiden Ansichten gerade zu sehen ist, und nie bei einem Tab-Wechsel.
@MainActor @Observable
final class LaunchRise {
    /// Die Pflanze hängt noch und wartet auf ihren Einsatz.
    private(set) var isHanging = true
    /// Ohne Gerätedaten hat sie sich schon grau aufgerichtet. Kommen danach Werte, wechselt nur noch die Farbe.
    @ObservationIgnored private var roseGrey = false
    @ObservationIgnored private var leftAt: ContinuousClock.Instant?

    /// Ein neuer Start: Beim nächsten Blick auf die Startseite richtet sie sich wieder auf.
    func begin() { isHanging = true; roseGrey = false }

    func release(hasData: Bool) { roseGrey = !hasData; isHanging = false }

    /// Fragt die Bühne einmal, wenn sie nach „Keine Verbindung“ erscheint.
    func takeGrey() -> Bool { defer { roseGrey = false }; return roseGrey }

    func scene(_ phase: ScenePhase) {
        if phase == .background { leftAt = .now; return }
        guard let left = leftAt else { return }
        leftAt = nil
        if LaunchRules.countsAsStart(away: .now - left) { begin() }
    }
}

nonisolated enum LaunchRules {
    /// iOS beendet Apps selten ganz: Nach dieser Zeit im Hintergrund zählt die Rückkehr als neuer Start (Entscheidung 75).
    static let awayLimit: Duration = .seconds(600)
    static func countsAsStart(away: Duration) -> Bool { away >= awayLimit }

    /// Mit Werten nur kurz, damit das Öffnen der App nicht den Anfang verdeckt. Ohne Werte bekommt das Gerät erst Zeit zu antworten.
    static func wait(hasData: Bool) -> Duration { hasData ? .seconds(0.35) : .seconds(2) }
}
