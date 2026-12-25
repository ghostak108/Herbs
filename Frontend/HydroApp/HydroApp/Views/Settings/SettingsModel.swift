import Foundation
import Observation

/// Konflikt beim Sichern: Das Gerät hat die Einstellungen zwischenzeitlich geändert (`409 rev_conflict`).
struct SettingsConflict: Equatable {
    /// Aktueller Stand am Gerät (`settings` neben `error`, API.md Abschnitt 8).
    var device: DeviceSettings
    /// Meine noch nicht gesicherten Änderungen.
    var changes: [SettingsChange]

    func summary(developer: Bool) -> String { changes.map { SettingsRules.summary($0, developer: developer) }.joined(separator: ", ") }
}

/// Bearbeitungszustand der Einstellungen: Basisstand (letzter bestätigter Gerätestand) und Entwurf.
/// Gesichert wird nur der Unterschied als Merge-Patch mit `settings_rev` (`PUT /settings`).
@MainActor
@Observable
final class SettingsModel {
    private let app: AppState
    /// Gerät, zu dem Basisstand und Entwurf gehören (`AppState.deviceEpoch`).
    private var epoch: Int

    /// Letzter Stand, den das Gerät bestätigt hat. Der Diff wird immer gegen ihn gebildet.
    private(set) var base: DeviceSettings?
    var draft: DeviceSettings?
    private(set) var isSaving = false
    private(set) var feedback: ControlFeedback?
    private(set) var conflict: SettingsConflict?
    /// Das Gerät hat die Einstellungen geändert, während ein Entwurf offen ist (Abgleich folgt beim Sichern).
    private(set) var deviceChangedMeanwhile = false
    /// Felder, deren Text gerade keine Zahl ist: solange nicht sichern.
    private(set) var invalidInputs: Set<String> = []
    /// Zählt jedes Verwerfen oder Ersetzen des Entwurfs; Textfelder lesen ihren Wert dann neu ein.
    private(set) var resetCount = 0

    init(app: AppState) {
        self.app = app
        epoch = app.deviceEpoch
        syncFromApp()
    }

    var changes: [SettingsChange] {
        guard let base, let draft else { return [] }
        return SettingsRules.changes(from: base, to: draft)
    }

    var hasChanges: Bool { !changes.isEmpty }

    var issues: [SettingsIssue] { draft.map(SettingsRules.issues(in:)) ?? [] }

    var canSave: Bool { hasChanges && issues.isEmpty && invalidInputs.isEmpty && !isSaving && conflict == nil }

    func setInvalidInput(_ key: String, _ invalid: Bool) {
        if invalid { invalidInputs.insert(key) } else { invalidInputs.remove(key) }
    }

    private func resetInputs() {
        invalidInputs = []
        resetCount += 1
    }

    func dismissFeedback() { feedback = nil }

    // MARK: Abgleich mit AppState

    /// Übernimmt neue Gerätedaten, solange nichts bearbeitet wurde. Mit offenem Entwurf bleibt der Entwurf
    /// unangetastet; der Abgleich passiert dann beim Sichern (`rev_conflict`). Ein anderes Gerät verwirft alles:
    /// Werte und Änderungen des alten dürfen dort weder stehen noch gesichert werden.
    func syncFromApp() {
        if epoch != app.deviceEpoch {
            epoch = app.deviceEpoch
            base = nil
            draft = nil
            conflict = nil
            feedback = nil
            deviceChangedMeanwhile = false
            resetInputs()
        }
        guard let latest = app.settings else { return }
        if base == nil || !hasChanges {
            base = latest
            draft = latest
            deviceChangedMeanwhile = false
        } else if latest.settingsRev != base?.settingsRev {
            deviceChangedMeanwhile = true
        }
    }

    /// Verwirft den Entwurf und lädt den letzten bekannten Gerätestand.
    func discard() {
        guard let latest = app.settings else { return }
        base = latest
        draft = latest
        deviceChangedMeanwhile = false
        conflict = nil
        feedback = nil
        resetInputs()
    }

    // MARK: Sichern

    /// `developer`: Fehlertexte nennen auch das technische Feld.
    func save(developer: Bool = false) async {
        syncFromApp()   // nie den Entwurf eines früheren Geräts senden
        guard let base, canSave else { return }
        let device = epoch
        isSaving = true
        feedback = nil
        defer { isSaving = false }

        let pending = changes
        let sent = draft
        do {
            let patch = try SettingsRules.patch(pending, settingsRev: base.settingsRev)
            let saved = try await app.client.updateSettings(patch)
            AppLog.note(.control, "Einstellungen gesichert")
            guard device == app.deviceEpoch else { return }
            finishSaving(with: saved, sent: sent)
        } catch {
            AppLog.problem(.control, "Einstellungen nicht gesichert", error)
            guard device == app.deviceEpoch else { return }
            if let error = error as? DeviceError { await handle(error, pending: pending, developer: developer); return }
            feedback = ControlFeedback(kind: .failure, text: DeviceError.transport(error.localizedDescription).germanMessage)
        }
    }

    /// Was während der Anfrage (bis 8 s) weiter geändert wurde, bleibt als ungesichert stehen.
    private func finishSaving(with saved: DeviceSettings, sent: DeviceSettings?) {
        let later = if let sent, let draft { SettingsRules.changes(from: sent, to: draft) } else { [SettingsChange]() }
        app.adoptSettings(saved)
        base = saved
        draft = SettingsRules.apply(later, to: saved)
        deviceChangedMeanwhile = false
        feedback = ControlFeedback(kind: .success, text: "Einstellungen gesichert.")
    }

    private func handle(_ error: DeviceError, pending: [SettingsChange], developer: Bool) async {
        guard error.code == "rev_conflict" else {
            feedback = ControlFeedback(kind: .failure, text: SettingsRules.message(for: error, developer: developer))
            return
        }
        // Gerätestand aus dem Fehlerbody, sonst per GET nachladen.
        var device = error.conflictSettings
        if device == nil {
            device = try? await app.client.settings()
            guard epoch == app.deviceEpoch else { return }
        }
        guard let device else {
            feedback = ControlFeedback(kind: .failure, text: error.germanMessage + " Der aktuelle Stand konnte nicht geladen werden.")
            return
        }
        app.adoptSettings(device)
        // Hat ein früherer (unbeantworteter) Versuch bereits gegriffen, steht mein Entwurf schon am Gerät.
        if let draft, SettingsRules.changes(from: device, to: draft).isEmpty {
            base = device
            self.draft = device
            deviceChangedMeanwhile = false
            feedback = ControlFeedback(kind: .success, text: "Die Änderungen waren schon am Gerät.")
            return
        }
        conflict = SettingsConflict(device: device, changes: pending)
    }

    // MARK: Konflikt auflösen

    /// Gerätestand übernehmen, eigene Änderungen verwerfen.
    func takeDeviceVersion() {
        guard let conflict else { return }
        base = conflict.device
        draft = conflict.device
        self.conflict = nil
        deviceChangedMeanwhile = false
        resetInputs()
        feedback = ControlFeedback(kind: .success, text: "Gerätestand übernommen. Deine Änderungen wurden verworfen.")
    }

    /// Eigene Änderungen auf den neuen Gerätestand legen. Gesichert wird erst nach erneutem Antippen von „Sichern“.
    func reapplyMyChanges() {
        guard let conflict else { return }
        base = conflict.device
        draft = SettingsRules.apply(conflict.changes, to: conflict.device)
        self.conflict = nil
        deviceChangedMeanwhile = false
        feedback = ControlFeedback(kind: .success, text: "Deine Änderungen liegen jetzt auf dem neuen Gerätestand. Bitte prüfen und erneut sichern.")
    }
}
