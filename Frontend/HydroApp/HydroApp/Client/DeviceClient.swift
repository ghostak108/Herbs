import Foundation

/// Meldungen des Live-Kanals (WebSocket beim echten Gerät).
nonisolated enum LiveUpdate: Sendable, Equatable {
    /// Verbindung steht (WebSocket `hello` empfangen).
    case connected(WSHello)
    /// Verbindung verloren. Der Client verbindet selbst neu (Backoff 1 s … 30 s, API.md Abschnitt 7)
    /// und meldet danach wieder `.connected`.
    case disconnected
    case state(DeviceState)
    /// Ein `state` kam an, passt aber nicht zum Vertrag. Die Verbindung steht, neue Werte gibt es nicht.
    case unreadableState(DeviceError)
    case event(DeviceEvent)
}

/// Einziger Zugriff der App auf das Gerät (APP-WORKFLOW.md Abschnitt 6, Regel 6).
/// Implementierungen: `MockDeviceClient` (Phase 2), `ESP32Client` (Phase 7).
/// Fehler werden als `DeviceError` geworfen.
nonisolated protocol DeviceClient: Sendable {
    /// `GET /info` (ohne Token).
    func info() async throws -> DeviceInfo
    /// `POST /pair`.
    func pair(pin: String, clientName: String) async throws -> PairResponse
    /// `DELETE /pair`: eigenes Token widerrufen.
    func unpair() async throws

    /// `GET /state`.
    func state() async throws -> DeviceState
    /// `GET /history`. `resolution` = gewünschte Bucket-Breite in s; das Gerät darf sie anheben
    /// (maßgeblich ist `HistoryResponse.resS`). `fields == nil`: alle installierten Messgrößen.
    func history(from: Date, to: Date, resolution: Int?, fields: [Metric]?) async throws -> HistoryResponse
    /// `GET /events`, neueste zuerst.
    func events(from: Date, to: Date, limit: Int) async throws -> [DeviceEvent]

    /// `GET /settings`.
    func settings() async throws -> DeviceSettings
    /// `PUT /settings` (Merge-Patch). Bei `rev_conflict` liefert `DeviceError.conflictSettings` den Gerätestand.
    func updateSettings(_ patch: SettingsPatch) async throws -> DeviceSettings

    /// `POST /control`. Dieselbe `requestId` erneut zu senden führt den Befehl nicht ein zweites Mal aus.
    func control(_ request: ControlRequest) async throws -> ControlResponse

    /// Live-Kanal. Endet erst, wenn der Konsument abbricht.
    func liveUpdates() -> AsyncStream<LiveUpdate>
}
