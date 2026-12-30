import Foundation
import Observation

/// Zustand der Verlaufsansicht: Auswahl und Zeitraum je Diagramm, Laden über `DeviceClient`, Aufbereitung im Hintergrund.
/// Diagramme mit gleichem Zeitraum teilen sich eine Anfrage, Anfragen laufen nie gleichzeitig: Der ESP32 liest sie von der microSD.
@MainActor
@Observable
final class HistoryModel {
    /// Alles, was das Laden neu anstößt (für `.task(id:)`). Geladen wird dann nur, was fehlt.
    struct LoadKey: Hashable {
        /// `AppState.deviceEpoch`: Ein anderes Gerät hat einen anderen Verlauf.
        var device: Int
        var ranges: [Metric: HistoryRange]
        var timeZone: TimeZone
    }

    /// Ein geladenes Diagramm. Alles darin gehört zusammen, auch wenn inzwischen ein anderer Zeitraum gewählt ist.
    struct LoadedChart: Equatable {
        var series: MetricSeries
        /// Nur bei Nährstoffen (`SimpleHistoryRules.showsBars`), sonst leer.
        var bars: [HistoryBar]
        var range: HistoryRange
        var window: ClosedRange<Date>
        /// Tatsächliche Bucket-Breite laut Antwort (das Gerät darf sie anheben).
        var resolution: Int
        var loadedAt: Date
    }

    /// Letzter abgeschlossener Versuch je Messgröße, auch ein gescheiterter.
    private struct Attempt {
        var range: HistoryRange
        var at: Date
    }

    /// Obergrenze je Linie nach dem Downsampling.
    nonisolated static let maxPointsPerLine = 1000
    static let refreshInterval: TimeInterval = 60

    /// pH nur mit verbautem Sensor, sonst stünde dort eine leere Karte.
    static func selectable(sensors: MetricMap<SensorStatus>?) -> [Metric] {
        Metric.allCases.filter { $0 != .ph || PhRules.isInstalled(sensors?[.ph]) }
    }

    var selected: Set<Metric>
    private(set) var charts: [Metric: LoadedChart] = [:]
    /// Meldung des letzten Versuchs, wenn er scheiterte. Ein Diagramm mit demselben Zeitraum bleibt trotzdem stehen.
    private(set) var failures: [Metric: String] = [:]
    private(set) var loading: Set<Metric> = []
    /// Zeitpunkt des letzten Ladeversuchs: Bezug für das Alter des letzten Werts, auch wenn nichts Neues kommt.
    private(set) var checkedAt: Date

    private var ranges: [Metric: HistoryRange]
    private let standardRange: HistoryRange
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private var attempts: [Metric: Attempt] = [:]
    /// Zu welchem Gerät `charts` gehört.
    @ObservationIgnored private var device: Int?
    @ObservationIgnored private var timeZone: TimeZone?
    @ObservationIgnored private var queue = RequestQueue()

    /// - Parameter defaults: Speicher für die Zeiträume; `nil` = nicht merken (Entwickler-Verlauf).
    init(selected: Set<Metric> = [.waterTempC, .ecMsCm], standardRange: HistoryRange = .day, defaults: UserDefaults? = nil,
         clock: @escaping () -> Date = Date.init) {
        self.selected = selected
        self.standardRange = standardRange
        self.defaults = defaults
        self.clock = clock
        checkedAt = clock()
        ranges = defaults.map(HistoryRangeStore.load) ?? [:]
    }

    // MARK: Auswahl

    func range(for metric: Metric) -> HistoryRange { ranges[metric] ?? standardRange }

    func setRange(_ range: HistoryRange, for metric: Metric) {
        guard range != self.range(for: metric) else { return }
        ranges[metric] = range
        failures[metric] = nil
        if let defaults { HistoryRangeStore.save(ranges, to: defaults) }
    }

    /// Ein Zeitraum für alle Diagramme (Entwickler-Verlauf).
    var sharedRange: HistoryRange {
        get { range(for: .ecMsCm) }
        set { for metric in Metric.allCases { setRange(newValue, for: metric) } }
    }

    func toggle(_ metric: Metric) {
        if selected.contains(metric) { selected.remove(metric) } else { selected.insert(metric) }
    }

    func key(device: Int, timeZone: TimeZone) -> LoadKey {
        LoadKey(device: device, ranges: Dictionary(uniqueKeysWithValues: selected.map { ($0, range(for: $0)) }), timeZone: timeZone)
    }

    // MARK: Abgeleitet

    /// Kein einziges Diagramm da und alle Versuche gescheitert: eine gemeinsame Meldung statt derselben auf jeder Karte.
    var commonFailure: String? {
        guard !selected.isEmpty, selected.allSatisfy({ charts[$0] == nil && failures[$0] != nil }) else { return nil }
        return Metric.allCases.lazy.filter(self.selected.contains).compactMap { self.failures[$0] }.first
    }

    /// Das letzte Nachladen scheiterte bei mindestens einem Diagramm, das deshalb den Stand davor zeigt.
    var refreshFailed: Bool { selected.contains { failures[$0] != nil && isCurrent($0) } }

    /// Ältester Stand der gezeigten Diagramme.
    var loadedAt: Date? { selected.compactMap { charts[$0]?.loadedAt }.min() }

    /// Zeigt das Diagramm den gewählten Zeitraum?
    func isCurrent(_ metric: Metric) -> Bool { charts[metric]?.range == range(for: metric) }

    // MARK: Laden

    /// Lädt, was fehlt, und danach jede Minute still nach, bis der aufrufende Task abgebrochen wird.
    /// `client` wird je Durchlauf neu geholt: Nach einem Neustart kann dasselbe Gerät eine andere Adresse haben.
    func run(device: Int, timeZone: TimeZone, client: () -> any DeviceClient) async {
        while !Task.isCancelled {
            await load(client: client(), device: device, timeZone: timeZone)
            // Ein Wechsel des Zeitraums startet diese Schleife neu; die anderen Diagramme behalten dabei ihren Takt.
            let next = selected.compactMap { attempts[$0]?.at }.min().map { $0.addingTimeInterval(Self.refreshInterval).timeIntervalSince(clock()) }
            try? await Task.sleep(for: .seconds(min(max(next ?? Self.refreshInterval, 1), Self.refreshInterval)))
        }
    }

    /// Lädt gescheiterte Diagramme sofort neu (Knopf „Erneut versuchen“).
    func retry(client: any DeviceClient, device: Int, timeZone: TimeZone) async {
        for metric in failures.keys { attempts[metric] = nil }
        await load(client: client, device: device, timeZone: timeZone)
    }

    /// Vergisst Fehler, damit das nächste Laden sie sofort neu versucht. `false`, wenn es keine gab.
    func forgetFailures() -> Bool {
        guard !failures.isEmpty else { return false }
        for metric in failures.keys { attempts[metric] = nil }
        failures = [:]
        return true
    }

    /// - Parameter force: auch Diagramme, die noch frisch sind (Ziehen zum Aktualisieren).
    func load(client: any DeviceClient, device: Int, timeZone: TimeZone, force: Bool = false) async {
        if device != self.device {
            self.device = device
            charts = [:]
            failures = [:]
            attempts = [:]
            loading = []
            // Eine hängende Anfrage an das alte Gerät soll das neue nicht aufhalten.
            queue = RequestQueue()
        }
        if timeZone != self.timeZone {
            self.timeZone = timeZone
            attempts = [:]
        }

        let queue = queue
        var done: Set<Metric> = []
        while let range = HistoryRange.allCases.first(where: { !due($0, force: force, done: done).isEmpty }) {
            await queue.enter()
            // Nach dem Warten neu nachsehen: Ein anderer Aufruf kann inzwischen geladen haben, oder die Auswahl ist eine andere.
            let metrics = due(range, force: force, done: done)
            if Task.isCancelled || self.device != device {
                queue.leave()
                return
            }
            if !metrics.isEmpty { await request(metrics, range: range, client: client, device: device, timeZone: timeZone) }
            queue.leave()
            if Task.isCancelled || self.device != device { return }
            // Wer unterwegs den Zeitraum gewechselt hat, ist noch nicht fertig.
            done.formUnion(metrics.filter { self.range(for: $0) == range })
        }
    }

    /// Gewählte Messgrößen dieses Zeitraums, die eine Anfrage brauchen.
    private func due(_ range: HistoryRange, force: Bool, done: Set<Metric>) -> [Metric] {
        Metric.allCases.filter { metric in
            guard selected.contains(metric), !done.contains(metric), self.range(for: metric) == range else { return false }
            guard !force, let attempt = attempts[metric], attempt.range == range else { return true }
            // Eine Sekunde Spielraum, damit Diagramme aus derselben Runde zusammenbleiben.
            return clock().timeIntervalSince(attempt.at) >= Self.refreshInterval - 1
        }
    }

    private func request(_ metrics: [Metric], range: HistoryRange, client: any DeviceClient, device: Int, timeZone: TimeZone) async {
        let now = clock()
        checkedAt = now
        loading.formUnion(metrics)
        defer { if self.device == device { loading.subtract(metrics) } }

        // Auf die Bucket-Grenze aufrunden, damit der aktuelle Bucket im Fenster liegt und die Achse ruhig bleibt.
        let res = Double(range.resolution)
        let to = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / res).rounded(.up) * res)
        let window = to.addingTimeInterval(-range.duration)...to
        // Der erste Balken beginnt an einer vollen Uhrzeit des Geräts, bei der Zeitumstellung bis zu einer Stunde vor dem Fenster.
        var from = window.lowerBound
        if metrics.contains(where: SimpleHistoryRules.showsBars),
           let first = HistoryBars.intervals(range: range, now: now, timeZone: timeZone).first?.start {
            from = min(from, Date(timeIntervalSince1970: (first.timeIntervalSince1970 / res).rounded(.down) * res))
        }

        /// Wer inzwischen einen anderen Zeitraum will oder abgewählt ist, für den gilt diese Antwort nicht mehr.
        func wanted() -> [Metric] {
            guard !Task.isCancelled, self.device == device else { return [] }
            return metrics.filter { selected.contains($0) && self.range(for: $0) == range }
        }

        do {
            let response = try await client.history(from: from, to: to, resolution: range.resolution, fields: metrics)
            guard !wanted().isEmpty else { return }
            let built = await Self.prepare(response, metrics: metrics, range: range, window: window, now: now, timeZone: timeZone)
            for metric in wanted() {
                charts[metric] = built[metric]
                failures[metric] = nil
                attempts[metric] = Attempt(range: range, at: now)
            }
        } catch is CancellationError {
            // Bricht nur der Aufrufer ab, ist das kein Gerätefehler: Der nächste Durchlauf lädt neu.
        } catch {
            let message = (error as? DeviceError ?? .transport(error.localizedDescription)).germanMessage
            for metric in wanted() {
                failures[metric] = message
                attempts[metric] = Attempt(range: range, at: now)
            }
        }
    }

    /// Rechnet im Hintergrund (bis 1000 Punkte je Messgröße).
    @concurrent
    private nonisolated static func prepare(_ response: HistoryResponse, metrics: [Metric], range: HistoryRange, window: ClosedRange<Date>, now: Date,
                                            timeZone: TimeZone) async -> [Metric: LoadedChart] {
        var visible = response
        visible.points = response.points.filter { $0.tUtc >= window.lowerBound }
        let series = SeriesBuilder.build(response: visible, metrics: metrics, maxPoints: maxPointsPerLine)
        return series.reduce(into: [:]) { result, entry in
            var bars: [HistoryBar] = []
            if SimpleHistoryRules.showsBars(entry.key) {
                let points = SeriesBuilder.segments(from: response.points, metric: entry.key).flatMap(\.points)
                bars = HistoryBars.build(points: points, range: range, resolution: response.resS, now: now, timeZone: timeZone)
            }
            result[entry.key] = LoadedChart(series: entry.value, bars: bars, range: range, window: window, resolution: response.resS, loadedAt: now)
        }
    }
}

/// Lässt Anfragen einzeln und in der Reihenfolge ihrer Ankunft durch. Wer abgebrochen wird, kommt trotzdem dran und gibt sofort weiter.
@MainActor
private final class RequestQueue {
    private var isBusy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func enter() async {
        guard isBusy else {
            isBusy = true
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// Der Platz geht direkt an den Nächsten, `isBusy` bleibt dabei gesetzt.
    func leave() {
        if waiting.isEmpty { isBusy = false } else { waiting.removeFirst().resume() }
    }
}

/// Gemerkter Zeitraum je Messgröße (nur diese App).
enum HistoryRangeStore {
    static let key = "historyRanges"

    /// Unbekanntes und Zeiträume, die der einfache Verlauf nicht anbietet, fallen weg: Dann gilt der Standard.
    static func load(from defaults: UserDefaults) -> [Metric: HistoryRange] {
        let stored = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
        return stored.reduce(into: [:]) { result, entry in
            guard let metric = Metric(rawValue: entry.key), let range = HistoryRange(rawValue: entry.value),
                  SimpleHistoryRules.ranges.contains(range) else { return }
            result[metric] = range
        }
    }

    static func save(_ ranges: [Metric: HistoryRange], to defaults: UserDefaults) {
        defaults.set(Dictionary(uniqueKeysWithValues: ranges.map { ($0.key.rawValue, $0.value.rawValue) }), forKey: key)
    }
}
