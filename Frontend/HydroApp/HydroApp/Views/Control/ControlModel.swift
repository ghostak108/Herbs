import Foundation
import Observation

/// Rückmeldung nach einem Befehl.
struct ControlFeedback: Identifiable, Equatable {
    enum Kind: Equatable { case success, failure }
    let id = UUID()
    var kind: Kind
    var text: String
}

/// Sendet Steuerbefehle über `DeviceClient` und hält den Zustand „läuft gerade / Ergebnis“.
/// Keine eigene Prüflogik: Ablehnungen des Geräts werden nur angezeigt.
@MainActor
@Observable
final class ControlModel {
    private let app: AppState
    /// Wie oft ein Befehl bei Zeitüberschreitung gesendet wird (dieselbe `request_id`, API.md Abschnitt 6).
    private let maxAttempts: Int

    private(set) var isSending = false
    private(set) var feedback: ControlFeedback?
    /// Gewünschte Dosiermenge (ml), vom UI per Stepper geändert.
    var volumeMl: Double = 1.0

    init(app: AppState, maxAttempts: Int = 2) {
        self.app = app
        self.maxAttempts = max(1, maxAttempts)
    }

    func dismissFeedback() { feedback = nil }

    // MARK: Befehle

    /// `plainLanguage`: Texte der einfachen Ansicht („Pumpe“ statt „Tauchpumpe“, Alltagsfehler).
    func setCirculation(_ mode: CirculationSetMode, plainLanguage: Bool = false) async {
        let label: String = switch mode {
        case .on: "Tauchpumpe eingeschaltet."
        case .off: "Tauchpumpe ausgeschaltet."
        case .auto: "Tauchpumpe folgt wieder dem Zeitplan."
        }
        // E3: In „Pflege“ zeigen Knopf (Pause/Weiter) und Statuspille den neuen Zustand; nur Fehler bekommen eine Karte.
        await send(.circulationSet(mode), errorText: Self.errorText(plain: plainLanguage), showSuccess: !plainLanguage) { _ in label }
    }

    /// Fehlertext-Umsetzer der einfachen Ansicht (`nil` = Standard der Entwickleransicht).
    private static func errorText(plain: Bool) -> ((DeviceError) -> String)? {
        guard plain else { return nil }
        return { error in CareRules.message(for: error) }
    }

    func startDosing() async {
        let ml = volumeMl
        await send(.dosingStart(volumeMl: ml)) { response in
            var text = "Dosierung von \(ControlRules.number(response.volumeMl ?? ml)) ml gestartet."
            if let s = response.estimatedDurationS { text += " Dauer etwa \(s.rounded().clampedInt) s." }
            return text
        }
    }

    func stopDosing(plainLanguage: Bool = false) async {
        await send(.dosingStop, errorText: Self.errorText(plain: plainLanguage)) { response in
            let dosed = response.dosedMl ?? 0
            if plainLanguage {
                return dosed > 0 ? "Düngen gestoppt. Es wurden etwa \(ControlRules.number(dosed)) ml gegeben."
                                 : "Es wurde gerade kein Dünger gegeben."
            }
            return dosed > 0 ? "Dosierung gestoppt, \(ControlRules.number(dosed)) ml gefördert."
                             : "Keine Dosierung aktiv. Es wurde nichts gefördert."
        }
    }

    // MARK: Einfache Ansicht („Pflege“)

    /// Ersetzt den Zeitplan der Tauchpumpe durch eine Vorlage. Die Vorlage ersetzt ohnehin die ganze Zeitplan-Liste,
    /// es gibt keinen halbfertigen Entwurf, der bei einem Konflikt verloren gehen könnte.
    func applyTemplate(_ template: ScheduleTemplate) async {
        await patchSettings { patch in
            try patch.replaceCirculationSchedules(template.schedules())
        }
    }

    /// Schaltet das automatische Düngen ein oder aus (`auto_dosing.enabled`). Alle anderen Regelwerte bleiben
    /// unberührt; sie legt die Firmware fest, nicht die App.
    func setAutoDosing(enabled: Bool) async {
        await patchSettings { patch in
            patch.setAutoDosingEnabled(enabled)
        }
    }

    /// `PUT /settings` als Merge-Patch mit `settings_rev`. Bei `rev_conflict` wird einmal mit der neuen Revision wiederholt.
    private func patchSettings(build: (inout SettingsPatch) throws -> Void) async {
        guard !isSending else { return }
        guard let settings = app.settings else {
            feedback = ControlFeedback(kind: .failure, text: "Die Einstellungen sind noch nicht geladen. Versuche es gleich noch einmal.")
            return
        }
        isSending = true
        feedback = nil
        defer { isSending = false }

        let epoch = app.deviceEpoch
        var rev = settings.settingsRev
        for attempt in 0..<2 {
            do {
                var patch = SettingsPatch(settingsRev: rev)
                try build(&patch)
                let saved = try await app.client.updateSettings(patch)
                guard epoch == app.deviceEpoch else { return }   // Antwort eines früheren Geräts
                app.adoptSettings(saved)
                return  // E4: keine Erfolgskarte, Rhythmus-Zeile und Schalter zeigen den neuen Zustand; Fehlerkarten bleiben

            } catch let error as DeviceError {
                guard epoch == app.deviceEpoch else { return }
                if error.code == "rev_conflict", attempt == 0 {
                    if let device = error.conflictSettings {
                        app.adoptSettings(device)
                    } else {
                        await app.reloadSettings()
                        guard epoch == app.deviceEpoch else { return }   // sonst ginge die Wiederholung ans neue Gerät
                    }
                    rev = app.settings?.settingsRev ?? rev
                    continue
                }
                feedback = ControlFeedback(kind: .failure, text: CareRules.message(for: error))
                return
            } catch {
                feedback = ControlFeedback(kind: .failure, text: DeviceError.transport(error.localizedDescription).germanMessage)
                return
            }
        }
    }

    // MARK: Senden

    /// Ein Befehl = eine `request_id`. Bei `timeout` wird mit **derselben** ID wiederholt, damit das Gerät
    /// nicht doppelt ausführt. Alle anderen Fehler werden nicht wiederholt.
    /// `errorText` ersetzt bei Bedarf den Fehlertext (einfache Ansicht); Standard ist `ControlRules.message`.
    @discardableResult
    func send(_ command: ControlCommand, errorText: ((DeviceError) -> String)? = nil, showSuccess: Bool = true,
              success: (ControlResponse) -> String) async -> ControlResponse? {
        guard !isSending else { return nil }
        isSending = true
        feedback = nil
        defer { isSending = false }

        let request = ControlRequest(command: command)
        var attempt = 0
        while true {
            attempt += 1
            do {
                let response = try await app.client.control(request)
                if showSuccess { feedback = ControlFeedback(kind: .success, text: success(response)) }
                await app.refreshState()
                return response
            } catch let error as DeviceError {
                if error == .timeout, attempt < maxAttempts { continue }
                feedback = ControlFeedback(kind: .failure, text: (errorText ?? ControlRules.message(for:))(error))
                await app.refreshState()
                return nil
            } catch {
                feedback = ControlFeedback(kind: .failure, text: DeviceError.transport(error.localizedDescription).germanMessage)
                return nil
            }
        }
    }
}
