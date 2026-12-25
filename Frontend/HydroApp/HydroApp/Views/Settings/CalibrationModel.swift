import Foundation
import Observation

/// Ablauf der Kalibrierung der Dosierpumpe (API.md Abschnitt 8):
/// 1. `dosing_calibrate` mit `steps` senden, die Pumpe fördert in ein Messgefäß.
/// 2. Gemessene Menge in ml eingeben.
/// 3. `steps_per_ml = steps / gemessene_ml` per `PUT /settings` sichern (zusammen mit dem Düngernamen).
///
/// Als Assistent in fünf Schritten (Schritt 14b): 1 Messbecher, 2 Schlauch, 3 Testlauf, 4 Menge ablesen, 5 Name und Speichern.
@MainActor
@Observable
final class CalibrationModel {
    enum Phase: Equatable {
        case ready
        case running(estimatedS: Double)
        case measuring
        case saving
        case done(stepsPerMl: Double)
    }

    private let app: AppState
    /// Sendet den Kalibrierlauf (eine `request_id`, Wiederholung bei Timeout) und liefert Fehlertexte.
    let control: ControlModel

    private(set) var phase: Phase = .ready
    private(set) var saveFailure: String?
    var steps: Int
    var measuredText = ""
    var fertilizerName = ""
    /// Seite vor dem Lauf: 0 Messbecher, 1 Schlauch, 2 Testlauf starten.
    private(set) var introPage = 0
    /// Schritt 5 (Name und Speichern) ist offen.
    private(set) var naming = false

    /// Kurz nach „Weiter“ und „Lauf abbrechen“: „Testlauf starten“ erscheint an derselben Stelle, ein Doppeltipp darf die Pumpe nicht starten.
    private(set) var startLocked = false
    /// Dauer dieser Sperre in Sekunden.
    static let startLock: TimeInterval = 1.5
    private var unlockTask: Task<Void, Never>?

    static let stepCount = 5

    /// Nummer des aktuellen Assistenten-Schritts (1 bis 5); nach dem Speichern 5.
    var stepNumber: Int {
        switch phase {
        case .ready: introPage + 1
        case .running: 3
        case .measuring: naming ? 5 : 4
        case .saving, .done: 5
        }
    }

    func next() {
        guard phase == .ready, introPage < 2 else { return }
        introPage += 1
        if introPage == 2 { lockStart() }
    }
    func back() {
        if naming, phase == .measuring { naming = false } else if phase == .ready, introPage > 0 { introPage -= 1 }
    }
    /// Von Schritt 4 zu Schritt 5, nur mit brauchbarer Menge.
    func proceedToNaming() {
        guard phase == .measuring, proposal != nil else { return }
        naming = true
    }

    var canSave: Bool { proposal != nil && SettingsRules.cleanedFertilizerName(fertilizerName) != nil && phase == .measuring }

    init(app: AppState, maxAttempts: Int = 2) {
        self.app = app
        self.control = ControlModel(app: app, maxAttempts: maxAttempts)
        self.steps = SettingsRules.defaultSteps(app.settings?.hardLimits)
    }

    var maxSteps: Int { app.settings?.hardLimits.maxCalibrationSteps ?? SettingsRules.defaultCalibrationSteps }
    var currentStepsPerMl: Double? { app.settings?.dosing.stepsPerMl }

    var measuredMl: Double? { SettingsRules.parseMl(measuredText) }

    /// Neuer Wert aus der Messung (nil, solange die Eingabe fehlt oder unbrauchbar ist).
    var proposal: Double? { measuredMl.flatMap { SettingsRules.stepsPerMl(steps: steps, measuredMl: $0) } }

    var warning: String? {
        guard let proposal else { return nil }
        if let measuredMl, let text = SettingsRules.measurementWarning(steps: steps, measuredMl: measuredMl) { return text }
        guard let old = currentStepsPerMl else { return nil }
        return SettingsRules.calibrationWarning(new: proposal, old: old)
    }

    /// Laufzeit des Testlaufs in Sekunden (Schritte × 10 ms).
    var runSeconds: Double { SettingsRules.runSeconds(steps: steps) }

    /// Menge, die der Lauf mit dem bisherigen Wert fördern sollte.
    var expectedMl: Double? { currentStepsPerMl.flatMap { SettingsRules.expectedMl(steps: steps, stepsPerMl: $0) } }

    // MARK: Schritt 1: Kalibrierlauf

    func startRun() async {
        guard phase == .ready, !startLocked else { return }
        let count = min(max(steps, 1), maxSteps)
        steps = count
        guard let response = await control.send(.dosingCalibrate(steps: count), success: { _ in "Kalibrierlauf gestartet." }) else { return }
        let estimate = response.estimatedDurationS ?? 0
        phase = .running(estimatedS: estimate)
        await waitForPump(estimatedS: estimate)
    }

    /// Wartet, bis der Zustand nicht mehr „läuft“ meldet (Live-Kanal oder REST), höchstens Schätzung + 10 s.
    private func waitForPump(estimatedS: Double) async {
        let deadline = Date().addingTimeInterval(estimatedS + 10)
        while !Task.isCancelled, case .running = phase {
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { return }
            if app.connection != .live { await app.refreshState() }
            let dosing = app.state?.actuators.dosing.state
            if (dosing != nil && dosing != .running) || Date() > deadline {
                phase = .measuring
            }
        }
    }

    /// Lauf abbrechen (Sicherheitsaktion, keine Bestätigung nötig).
    func stopRun() async {
        await control.stopDosing()
        guard case .running = phase else { return }
        lockStart()
        phase = .ready
    }

    private func lockStart() {
        startLocked = true
        unlockTask?.cancel()
        unlockTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.startLock))
            if !Task.isCancelled { self?.startLocked = false }
        }
    }

    /// Zurück zum Start (z. B. für eine zweite Messung).
    func restart() {
        phase = .ready
        introPage = 2
        naming = false
        measuredText = ""
        saveFailure = nil
    }

    // MARK: Schritt 3: steps_per_ml sichern

    func save() async {
        guard phase == .measuring, let value = proposal, let current = app.settings else { return }
        phase = .saving
        saveFailure = nil
        do {
            let saved = try await put(value, name: SettingsRules.cleanedFertilizerName(fertilizerName), rev: current.settingsRev)
            app.adoptSettings(saved)
            await app.refreshState()
            phase = .done(stepsPerMl: saved.dosing.stepsPerMl)
        } catch let error as DeviceError {
            saveFailure = SettingsRules.message(for: error, developer: true)
            phase = .measuring
        } catch {
            saveFailure = DeviceError.transport(error.localizedDescription).germanMessage
            phase = .measuring
        }
    }

    /// `steps_per_ml` ist unabhängig von allen anderen Feldern: Bei `rev_conflict` genügt es, die neue Revision
    /// zu übernehmen und einmal erneut zu senden (andere Änderungen am Gerät bleiben erhalten).
    private func put(_ value: Double, name: String? = nil, rev: Int) async throws -> DeviceSettings {
        var patch = SettingsPatch(settingsRev: rev)
        patch.setStepsPerMl(value)
        if let name { patch.setFertilizerName(name) }
        do {
            return try await app.client.updateSettings(patch)
        } catch let error as DeviceError where error.code == "rev_conflict" {
            let device: DeviceSettings
            if let conflictSettings = error.conflictSettings { device = conflictSettings } else { device = try await app.client.settings() }
            app.adoptSettings(device)
            var retry = SettingsPatch(settingsRev: device.settingsRev)
            retry.setStepsPerMl(value)
            if let name { retry.setFertilizerName(name) }
            return try await app.client.updateSettings(retry)
        }
    }

    // MARK: Zurück auf Werk (API.md Abschnitt 8: `steps_per_ml = factory_steps_per_ml`)

    /// Setzt den Werkswert; das Gerät stellt `calibration_source` selbst auf `factory`. `nil` = Erfolg, sonst Fehlertext.
    func resetToFactory() async -> String? {
        guard let dosing = app.settings?.dosing, SettingsRules.canResetToFactory(dosing),
              let factory = dosing.factoryStepsPerMl, let rev = app.settings?.settingsRev else { return "Es gibt keinen Werkswert." }
        do {
            let saved = try await put(factory, rev: rev)
            app.adoptSettings(saved)
            await app.refreshState()
            return nil
        } catch let error as DeviceError {
            return SettingsRules.message(for: error, developer: true)
        } catch {
            return DeviceError.transport(error.localizedDescription).germanMessage
        }
    }
}
