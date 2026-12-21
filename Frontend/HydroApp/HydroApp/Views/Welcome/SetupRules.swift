import Foundation

// Regeln und Texte der Einrichtung beim ersten Start (N3). Nur Foundation, damit `run-setup-tests.sh` sie ohne UI prüft.
// Kein Provisioning (BLE/Hotspot): `API.md` legt es nicht fest. Die App sucht ein Gerät, das schon im WLAN ist.

nonisolated enum SetupStep: Int, CaseIterable, Sendable {
    case device, pairing, name, herbs, summary
}

nonisolated enum SetupRules {
    /// `@AppStorage`-Merker: `true`, sobald die Einrichtung einmal bis zum Ende durchlaufen wurde.
    static let doneKey = "setupDone"
    /// Debug (Mock): Die simulierte Suche findet nichts.
    static let debugNothingKey = "debugSetupNothingFound"
    /// Debug (Mock): Das simulierte Gerät verlangt eine PIN.
    static let debugPinKey = "debugSetupNeedsPin"
    /// Nur Debug: die PIN des simulierten Geräts (kein echter Wert).
    static let debugPin = "123456"

    /// Nach dieser Zeit ohne Fund kommen die Hinweise auch dann, wenn die Suche noch läuft (Sekunden).
    static let searchTimeout: TimeInterval = 15
    /// Dauer der simulierten Suche im Mock (Sekunden).
    static let simulatedSearch: TimeInterval = 2.5
    /// Kurze Pause vor dem Start der Suche, damit die Erklärung zum iOS-Dialog zuerst zu lesen ist (Sekunden).
    static let explainDelay: TimeInterval = 1.2

    /// Kräuterart: feste Vorgabe, weil `API.md` kein Feld dafür kennt (Entscheidung 22 offen).
    static let herbsKind = "Küchenkräuter"
    static let herbsText = "Herbs ist für Küchenkräuter gemacht. Grenzen und Zeitpläne bleiben auf den Werten, die dein Herbs mitbringt. Anpassen kannst du sie später in den Einstellungen. Luft und Licht zeigt dir Herbs, sobald die passenden Sensoren eingebaut sind."

    static let askText = "Gleich fragt iOS, ob Herbs dein Gerät im Netzwerk suchen darf. Tippe dann auf „Erlauben“."
    /// Die Adresse von Hand (Ausweg, App Review 5.1.1(iv)) bietet die Karte darunter an.
    static let deniedText = "Herbs darf das lokale Netzwerk nicht benutzen und kann dein Gerät deshalb nicht suchen. Erlaube es in den iOS-Einstellungen unter „Lokales Netzwerk“."

    /// Prüfliste, wenn nichts gefunden wurde.
    static let notFoundHints: [(symbol: String, text: String)] = [
        ("powerplug", "Ist Herbs an den Strom angeschlossen?"),
        ("wifi", "Herbs funkt nur im 2,4-GHz-WLAN."),
        ("iphone.and.arrow.forward", "Telefon und Herbs müssen im selben Netz sein."),
    ]

    /// Schritte der Reihe nach; die PIN-Seite gibt es nur, wenn das Gerät eine verlangt.
    static func steps(pairingNeeded: Bool) -> [SetupStep] {
        pairingNeeded ? SetupStep.allCases : SetupStep.allCases.filter { $0 != .pairing }
    }

    /// Nummer (ab 1) für „Schritt x von y“; außerhalb der Liste 1.
    static func number(of step: SetupStep, pairingNeeded: Bool) -> Int {
        (steps(pairingNeeded: pairingNeeded).firstIndex(of: step) ?? 0) + 1
    }

    static func count(pairingNeeded: Bool) -> Int { steps(pairingNeeded: pairingNeeded).count }

    static func next(after step: SetupStep, pairingNeeded: Bool) -> SetupStep? {
        let list = steps(pairingNeeded: pairingNeeded)
        guard let i = list.firstIndex(of: step), i + 1 < list.count else { return nil }
        return list[i + 1]
    }

    static func previous(before step: SetupStep, pairingNeeded: Bool) -> SetupStep? {
        let list = steps(pairingNeeded: pairingNeeded)
        guard let i = list.firstIndex(of: step), i > 0 else { return nil }
        return list[i - 1]
    }

    /// Gerätename: ohne Leerzeichen am Rand, nicht leer (wie `SettingsRules`, API.md Abschnitt 8).
    static func cleanedName(_ input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// PIN ohne Leerzeichen am Rand, nicht leer; Länge und Zeichen legt das Gerät fest (`API.md` Abschnitt 2).
    static func cleanedPin(_ input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
