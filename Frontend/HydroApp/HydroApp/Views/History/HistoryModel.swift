import Foundation
import Observation

/// Zustand der Verlaufsansicht: Auswahl, Laden über `DeviceClient`, Aufbereitung im Hintergrund.
@MainActor
@Observable
final class HistoryModel {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    /// Alles, was ein neues Laden auslöst (für `.task(id:)`).
    struct LoadKey: Hashable {
        var range: HistoryRange
        var metrics: [Metric]
    }

    /// Ohne `ph`: laut API.md nicht verbaut.
    static let selectable: [Metric] = Metric.allCases.filter { $0 != .ph }
    /// Obergrenze je Linie nach dem Downsampling.
    static let maxPointsPerLine = 1000

    var range: HistoryRange = .day
    var selected: Set<Metric> = [.waterTempC, .ecMsCm]

    private(set) var phase: Phase = .idle
    private(set) var series: [Metric: MetricSeries] = [:]
    /// Tatsächliche Bucket-Breite laut Antwort (das Gerät darf sie anheben).
    private(set) var resolvedResolution: Int?
    /// Zeitfenster der gezeigten Daten (passt zu `series`, nicht zur aktuellen Auswahl).
    private(set) var window: ClosedRange<Date>?
    private(set) var loadedRange: HistoryRange?

    var key: LoadKey {
        // Alle Messgrößen statt `selectable`: der einfache Verlauf wählt bei vorhandenem Sensor auch `ph`.
        LoadKey(range: range, metrics: Metric.allCases.filter(selected.contains))
    }

    func toggle(_ metric: Metric) {
        if selected.contains(metric) { selected.remove(metric) } else { selected.insert(metric) }
    }

    /// Lädt einmal und danach jede Minute still nach, bis der aufrufende Task abgebrochen wird.
    func run(client: any DeviceClient) async {
        await load(client: client, silent: false)
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(60))
            if Task.isCancelled { break }
            await load(client: client, silent: true)
        }
    }

    func load(client: any DeviceClient, silent: Bool) async {
        let key = key
        guard !key.metrics.isEmpty else {
            phase = .idle
            return
        }
        if !silent { phase = .loading }

        // Auf die Bucket-Grenze aufrunden, damit der aktuelle Bucket im Fenster liegt und die Achse ruhig bleibt.
        let res = Double(key.range.resolution)
        let to = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / res).rounded(.up) * res)
        let from = to.addingTimeInterval(-key.range.duration)

        do {
            let response = try await client.history(from: from, to: to, resolution: key.range.resolution, fields: key.metrics)
            if Task.isCancelled { return }
            let metrics = key.metrics
            let maxPoints = Self.maxPointsPerLine
            let built = await Task.detached(priority: .userInitiated) {
                SeriesBuilder.build(response: response, metrics: metrics, maxPoints: maxPoints)
            }.value
            if Task.isCancelled { return }
            series = built
            resolvedResolution = response.resS
            window = from...to
            loadedRange = key.range
            phase = .loaded
        } catch is CancellationError {
            return
        } catch let error as DeviceError {
            if !Task.isCancelled { phase = .failed(error.germanMessage) }
        } catch {
            if !Task.isCancelled { phase = .failed(DeviceError.transport(error.localizedDescription).germanMessage) }
        }
    }
}
