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
    /// Warum der letzte Lauf nicht zählt; steht am Schritt „Testlauf starten“.
    private(set) var runProblem: String?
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

    /// Gerät, an dem gemessen wurde: Der Wert gehört nur zu dessen Pumpe.
    private var runEpoch: Int?
    /// Nummer des Laufs: Ein früheres Warten darf den nächsten Lauf nicht verändern.
    private var runID = 0
    /// So lange nach dem erwarteten Ende wartet die App auf das Ergebnis vom Gerät (Startwert, nicht gemessen).
    private static let resultGrace: TimeInterval = 30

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
        guard phase == .ready, !startLocked, !control.isSending else { return }
        let count = min(max(steps, 1), maxSteps)
        steps = count
        runProblem = nil
        runEpoch = app.deviceEpoch
        runID += 1
        let id = runID, begin = Date()
        let known = Set(finishedRuns.map(\.id))
        // Sofort „läuft“, nicht erst nach der Antwort: Die Pumpe kann schon laufen, „Lauf abbrechen“ muss da sein.
        phase = .running(estimatedS: runSeconds)
        var job: String?
        switch await control.startCalibration(steps: count) {
        case .accepted(let response): job = response.jobId
        case .unclear(let running):
            // Antwort verloren: Meldet das Gerät einen Lauf, ist es dieser. Sonst zeigt sich im Warten, was war.
            control.dismissFeedback()
            job = running ? app.state?.actuators.dosing.jobId : nil
        case .rejected, .dropped:
            if id == runID, isRunning { phase = .ready }
            return
        case .stopped: break   // `stopRun` entscheidet; ohne Bestätigung läuft das Warten weiter
        }
        await waitForResult(id: id, job: job, known: known, begin: begin)
    }

    private var isRunning: Bool { if case .running = phase { true } else { false } }
    private var finishedRuns: [DeviceEvent] { app.recentEvents.filter { $0.type == "dosing_finished" } }

    /// Wartet auf `dosing_finished` dieses Laufs. Nur damit steht fest, dass er ganz durchlief: „Läuft nicht mehr“ gilt auch nach
    /// einem Abbruch, und dann ergäbe die Messung zu viele Schritte je ml, also später zu große Dosen.
    private func waitForResult(id: Int, job startJob: String?, known: Set<String>, begin: Date) async {
        var job = startJob
        var resting = 0   // frische Zustände ohne laufende Pumpe
        let deadline = Date().addingTimeInterval(runSeconds + Self.resultGrace)
        while !Task.isCancelled, id == runID, isRunning {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, id == runID, isRunning else { return }
            guard runEpoch == app.deviceEpoch else { return endRun(Self.deviceChangedText) }
            let asked = Date()
            if app.connection != .live { await app.refreshState() }
            let isFresh = app.connection == .live || (app.lastDataAt.map { $0 >= asked } ?? false)
            let dosing = app.state?.actuators.dosing
            if isFresh, dosing?.state == .running {
                if job == nil { job = dosing?.jobId }
            } else if isFresh {
                resting += 1
                // Steht, aber das Ereignis fehlt noch: nachfragen, nicht jede Sekunde (ESP32).
                if job != nil, resting % 3 == 1, result(of: job, known: known, begin: begin) == nil { await app.refreshEvents() }
            }
            guard id == runID, isRunning, runEpoch == app.deviceEpoch else { continue }
            if let completed = result(of: job, known: known, begin: begin) {
                if completed { phase = .measuring } else { endRun("Der Lauf endete vorzeitig. Leere den Becher und wiederhole ihn.") }
            } else if isFresh && dosing?.state == .running {
                continue
            } else if Date() > deadline || (job == nil && resting >= 3) {   // ohne Auftragsnummer gibt es kein Ergebnis
                endRun("Unklar, ob der Lauf ganz durchlief. Leere den Becher und wiederhole ihn.")
            }
        }
    }

    /// `true`: ganz durchgelaufen, `false`: abgebrochen, `nil`: noch kein Ergebnis. Auftragsnummern können sich nach einem Neustart
    /// des Geräts wiederholen, deshalb zählen nur neue Ereignisse (5 min Spielraum für die Uhr des Geräts).
    private func result(of job: String?, known: Set<String>, begin: Date) -> Bool? {
        guard let job else { return nil }
        let event = finishedRuns.first { $0.data["job_id"]?.string == job && !known.contains($0.id) && $0.tUtc > begin.addingTimeInterval(-300) }
        return event.map { $0.data["aborted"]?.bool == false }
    }

    /// Lauf zählt nicht: zurück zu „Testlauf starten“, mit Grund.
    private func endRun(_ problem: String) {
        lockStart()
        introPage = 2
        phase = .ready
        runProblem = problem
    }

    /// Lauf abbrechen (Sicherheitsaktion, keine Bestätigung nötig). Ohne Bestätigung vom Gerät bleibt die Anzeige auf „läuft“.
    /// `true`, wenn danach kein Lauf mehr aktiv ist.
    @discardableResult
    func stopRun() async -> Bool {
        let confirmed = await control.stopDosing()
        guard isRunning else { return true }
        guard confirmed else { return false }
        endRun("Abgebrochen. Leere den Becher vor dem nächsten Lauf.")
        return true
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
        runProblem = nil
    }

    // MARK: Schritt 3: steps_per_ml sichern

    func save() async {
        guard phase == .measuring, let value = proposal, let current = app.settings else { return }
        guard let epoch = runEpoch, epoch == app.deviceEpoch else { return discardMeasurement() }
        phase = .saving
        saveFailure = nil
        do {
            let saved = try await put(value, name: SettingsRules.cleanedFertilizerName(fertilizerName), rev: current.settingsRev, epoch: epoch)
            app.adoptSettings(saved)
            await app.refreshState()
            phase = .done(stepsPerMl: saved.dosing.stepsPerMl)
        } catch is DeviceChanged {
            discardMeasurement()
        } catch let error as DeviceError {
            saveFailure = SettingsRules.message(for: error, developer: true)
            phase = .measuring
        } catch {
            saveFailure = DeviceError.transport(error.localizedDescription).germanMessage
            phase = .measuring
        }
    }

    private struct DeviceChanged: Error {}
    private static let deviceChangedText = "Das Gerät wurde gewechselt. Miss dort neu."

    private func discardMeasurement() {
        restart()
        endRun(Self.deviceChangedText)
    }

    /// `steps_per_ml` ist unabhängig von allen anderen Feldern: Bei `rev_conflict` genügt es, die neue Revision
    /// zu übernehmen und einmal erneut zu senden (andere Änderungen am Gerät bleiben erhalten).
    /// Nach einem Gerätewechsel geht nichts mehr raus, und eine späte Antwort des alten Geräts wird nicht übernommen (`DeviceChanged`).
    private func put(_ value: Double, name: String? = nil, rev: Int, epoch: Int) async throws -> DeviceSettings {
        func attempt(rev: Int) async throws -> DeviceSettings {
            guard epoch == app.deviceEpoch else { throw DeviceChanged() }
            var patch = SettingsPatch(settingsRev: rev)
            patch.setStepsPerMl(value)
            if let name { patch.setFertilizerName(name) }
            let result: Result<DeviceSettings, Error>
            do { result = .success(try await app.client.updateSettings(patch)) } catch { result = .failure(error) }
            guard epoch == app.deviceEpoch else { throw DeviceChanged() }
            return try result.get()
        }
        do {
            return try await attempt(rev: rev)
        } catch let error as DeviceError where error.code == "rev_conflict" {
            let device: DeviceSettings
            if let conflictSettings = error.conflictSettings { device = conflictSettings } else { device = try await app.client.settings() }
            guard epoch == app.deviceEpoch else { throw DeviceChanged() }
            app.adoptSettings(device)
            return try await attempt(rev: device.settingsRev)
        }
    }

    // MARK: Zurück auf Werk (API.md Abschnitt 8: `steps_per_ml = factory_steps_per_ml`)

    /// Setzt den Werkswert; das Gerät stellt `calibration_source` selbst auf `factory`. `nil` = Erfolg, sonst Fehlertext.
    func resetToFactory() async -> String? {
        guard let dosing = app.settings?.dosing, SettingsRules.canResetToFactory(dosing),
              let factory = dosing.factoryStepsPerMl, let rev = app.settings?.settingsRev else { return "Es gibt keinen Werkswert." }
        do {
            let saved = try await put(factory, rev: rev, epoch: app.deviceEpoch)
            app.adoptSettings(saved)
            await app.refreshState()
            return nil
        } catch is DeviceChanged {
            return "Das Gerät wurde gewechselt, es wurde nichts übernommen."
        } catch let error as DeviceError {
            return SettingsRules.message(for: error, developer: true)
        } catch {
            return DeviceError.transport(error.localizedDescription).germanMessage
        }
    }
}
