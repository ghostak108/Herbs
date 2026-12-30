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

    /// Pause vor der Nachfrage, wenn die Verbindung abriss: Sofort wäre sie meist noch weg.
    private let retryPause: Duration

    /// Ein Befehl wartet auf Antwort. Sperrt andere Befehle, nie den Stopp (C04).
    private(set) var isSending = false
    private(set) var feedback: ControlFeedback?
    /// Bestätigte Befehle ohne Erfolgskarte (einfache Ansicht, Start einer Dosierung); Auslöser der Haptik.
    private(set) var quietSuccesses = 0
    /// Gewünschte Dosiermenge (ml), vom UI per Stepper geändert.
    var volumeMl: Double = 1.0

    /// Dosis, deren Antwort verloren ging: Ob sie ankam, weiß nur das Gerät. Ein neuer Tipp mit gleicher Menge fragt mit
    /// derselben `request_id` nach, statt eine zweite Dosis zu geben.
    private struct OpenStart { var request: ControlRequest; var ml: Double; var epoch: Int }
    @ObservationIgnored private var openStart: OpenStart?
    /// Zählt Stopps: Ein Start, der davor begann, wird nicht mehr wiederholt.
    @ObservationIgnored private var stopCount = 0
    @ObservationIgnored private var stopTask: Task<Bool, Never>?
    /// Laufende Anfrage, die die Düngerpumpe startet; der Stopp bricht sie ab.
    @ObservationIgnored private var startCall: Task<ControlResponse, Error>?

    init(app: AppState, maxAttempts: Int = 2, retryPause: Duration = .seconds(1)) {
        self.app = app
        self.maxAttempts = max(1, maxAttempts)
        self.retryPause = retryPause
    }

    func dismissFeedback() { feedback = nil }

    // MARK: Befehle

    /// `plainLanguage`: Texte der einfachen Ansicht („Pumpe“ statt „Tauchpumpe“, Alltagsfehler).
    /// `pauseSeconds` nur bei `.off`; ohne Angabe pausiert das Gerät 1 h.
    func setCirculation(_ mode: CirculationSetMode, plainLanguage: Bool = false, pauseSeconds: Int? = nil) async {
        let label: String = switch mode {
        case .on: "Tauchpumpe eingeschaltet."
        case .off: "Tauchpumpe für 1 Stunde pausiert."
        case .auto: "Tauchpumpe folgt wieder dem Zeitplan."
        }
        // E3: In „Pflege“ zeigen Knopf (Pause/Weiter) und Statuspille den neuen Zustand; nur Fehler bekommen eine Karte.
        await send(ControlRequest(command: .circulationSet(mode), durationS: pauseSeconds), errorText: plainLanguage ? { CareRules.message(for: $0) } : nil, showSuccess: !plainLanguage) { _ in label }
    }

    func startDosing() async {
        let ml = volumeMl, epoch = app.deviceEpoch
        let open = openStart.flatMap { $0.epoch == epoch && abs($0.ml - ml) < 0.05 ? $0 : nil }
        let request = open?.request ?? ControlRequest(command: .dosingStart(volumeMl: ml))
        // Keine Erfolgskarte: Die Karte zeigt „Läuft“, und die Meldung läge bei großer Schrift genau darüber (C63).
        switch await send(request, showSuccess: false, unclearText: ControlRules.unclearDose) {
        case .accepted(let response):
            openStart = nil
            let dosing = app.state?.actuators.dosing
            if open != nil, dosing?.state != .running || dosing?.jobId != response.jobId {
                feedback = ControlFeedback(kind: .success, text: "Die Dosis ist angekommen und wurde nur einmal gegeben.")
            }
        case .unclear(let running):
            // Meldet das Gerät „läuft“, ist nichts mehr unklar.
            openStart = running ? nil : OpenStart(request: request, ml: ml, epoch: epoch)
            if running { feedback = nil; quietSuccesses += 1 }
        case .rejected: openStart = nil
        case .stopped, .dropped: break
        }
    }

    /// Kalibrierlauf (API.md Abschnitt 8); das Ergebnis wertet `CalibrationModel` aus.
    func startCalibration(steps: Int) async -> Outcome {
        await send(ControlRequest(command: .dosingCalibrate(steps: steps)), showSuccess: false)
    }

    /// Hält die Düngerpumpe an. Eigener Weg neben `isSending`: geht immer sofort raus, auch wenn ein anderer Befehl hängt,
    /// und beendet die Wiederholung eines wartenden Starts. `true` nur, wenn das Gerät den Stopp bestätigt hat.
    @discardableResult
    func stopDosing(plainLanguage: Bool = false) async -> Bool {
        if let stopTask { return await stopTask.value }   // Doppeltipp: derselbe Stopp
        stopCount += 1
        startCall?.cancel()
        let task = Task { await sendStop(plainLanguage: plainLanguage) }
        stopTask = task
        defer { stopTask = nil }
        return await task.value
    }

    private func sendStop(plainLanguage: Bool) async -> Bool {
        feedback = nil
        AppLog.note(.control, ControlCommand.dosingStop.logWord)
        switch await deliver(ControlRequest(command: .dosingStop)) {
        case .answered(let response):
            openStart = nil
            if plainLanguage {
                quietSuccesses += 1   // Karte und Knopf zeigen, dass nichts mehr läuft
            } else {
                let dosed = response.dosedMl ?? 0
                feedback = ControlFeedback(kind: .success, text: dosed > 0 ? "Dosierung gestoppt, \(ControlRules.number(dosed)) ml gefördert."
                                                                           : "Keine Dosierung aktiv. Es wurde nichts gefördert.")
            }
            await app.refreshState()
            return true
        case .failed(let error):
            let text = error.code == nil ? ControlRules.unconfirmedStop : (plainLanguage ? CareRules.message(for: error) : ControlRules.message(for: error))
            feedback = ControlFeedback(kind: .failure, text: text)
            await app.refreshState()
            return false
        case .superseded, .deviceChanged:
            return false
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
        let begin = ContinuousClock.now
        var rev = settings.settingsRev
        for attempt in 0..<2 {
            do {
                var patch = SettingsPatch(settingsRev: rev)
                try build(&patch)
                let saved = try await app.client.updateSettings(patch)
                AppLog.note(.control, "Einstellung gesichert", since: begin)
                guard epoch == app.deviceEpoch else { return }   // Antwort eines früheren Geräts
                app.adoptSettings(saved)
                return  // E4: keine Erfolgskarte, Rhythmus-Zeile und Schalter zeigen den neuen Zustand; Fehlerkarten bleiben

            } catch let error as DeviceError {
                AppLog.problem(.control, "Einstellung nicht gesichert", error, since: begin)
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

    /// Wie ein Befehl ausging.
    enum Outcome {
        case accepted(ControlResponse)
        /// Vom Gerät abgelehnt, also sicher nicht ausgeführt.
        case rejected
        /// Keine brauchbare Antwort: Der Befehl kann trotzdem gewirkt haben. `running`: Das Gerät meldet danach eine laufende Düngerpumpe.
        case unclear(running: Bool)
        /// Während des Wartens kam ein Stopp.
        case stopped
        /// Nicht gesendet (ein anderer Befehl wartet) oder das Gerät wurde gewechselt.
        case dropped
    }

    /// Ein Befehl = eine `request_id`. `errorText` ersetzt bei Bedarf den Fehlertext (einfache Ansicht), `unclearText` nur den ohne Antwort.
    @discardableResult
    private func send(_ request: ControlRequest, errorText: ((DeviceError) -> String)? = nil, showSuccess: Bool = true, unclearText: String? = nil,
                      success: (ControlResponse) -> String = { _ in "" }) async -> Outcome {
        guard !isSending else { return .dropped }
        isSending = true
        feedback = nil
        defer { isSending = false }

        let stops = stopCount
        AppLog.note(.control, request.command.logWord)
        switch await deliver(request, isWanted: { !request.command.startsDosingPump || stops == self.stopCount }) {
        case .answered(let response):
            if request.command.startsDosingPump, stops != stopCount {
                await stopLateStart(response)
                return .stopped
            }
            if showSuccess { feedback = ControlFeedback(kind: .success, text: success(response)) } else { quietSuccesses += 1 }
            await app.refreshState()
            return .accepted(response)
        case .failed(let error):
            let text = error.code == nil ? unclearText : nil
            feedback = ControlFeedback(kind: .failure, text: text ?? (errorText ?? ControlRules.message(for:))(error))
            let asked = Date()
            await app.refreshState()
            guard error.code == nil else { return .rejected }
            let isFresh = app.lastDataAt.map { $0 >= asked } ?? false
            return .unclear(running: isFresh && app.state?.actuators.dosing.state == .running)
        case .superseded: return .stopped
        case .deviceChanged: return .dropped
        }
    }

    /// Der Start kam trotz Stopp noch durch. Läuft genau dieser Auftrag, kam er erst nach dem Stopp an: noch einmal anhalten.
    private func stopLateStart(_ response: ControlResponse) async {
        _ = await stopTask?.value
        await app.refreshState()
        guard let dosing = app.state?.actuators.dosing, dosing.state == .running, dosing.jobId == response.jobId else { return }
        await stopDosing()
    }

    private enum Delivery {
        case answered(ControlResponse)
        case failed(DeviceError)
        /// Nicht mehr gewollt (Stopp).
        case superseded
        case deviceChanged
    }

    /// Bringt den Befehl zum Gerät. Bleibt die Antwort aus, fragt sie mit **derselben** `request_id` nach, das Gerät führt dann nicht doppelt
    /// aus (API.md Abschnitt 6). Ablehnungen und Abbrüche der App wiederholt sie nie. Nach einem Gerätewechsel geht nichts mehr raus.
    private func deliver(_ request: ControlRequest, isWanted: () -> Bool = { true }) async -> Delivery {
        let epoch = app.deviceEpoch
        let begin = ContinuousClock.now
        var attempt = 0
        while true {
            attempt += 1
            do {
                let response = try await call(request)
                guard epoch == app.deviceEpoch else { return .deviceChanged }
                AppLog.note(.control, "Befehl angenommen", since: begin)
                return .answered(response)
            } catch {
                guard epoch == app.deviceEpoch else { return .deviceChanged }
                guard isWanted() else { return .superseded }
                let failure = error as? DeviceError ?? .transport(error.localizedDescription)
                AppLog.problem(.control, "Befehl gescheitert", failure, since: begin)
                guard error is DeviceError, failure.code == nil, attempt < maxAttempts else { return .failed(failure) }
                guard failure != .timeout else { continue }
                try? await Task.sleep(for: retryPause)
                guard epoch == app.deviceEpoch else { return .deviceChanged }
                guard isWanted() else { return .superseded }
                if Task.isCancelled { return .failed(failure) }
            }
        }
    }

    /// Starts der Düngerpumpe laufen in einer eigenen Aufgabe, damit der Stopp sie abbrechen kann.
    private func call(_ request: ControlRequest) async throws -> ControlResponse {
        let client = app.client
        guard request.command.startsDosingPump else { return try await client.control(request) }
        let task = Task { try await client.control(request) }
        startCall = task
        defer { startCall = nil }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }
}
