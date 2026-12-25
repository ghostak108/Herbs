import Foundation
import Observation

/// Zustellweg einer Benachrichtigung. Die Regeln (`NotificationRules`) kennen ihn nicht: lokal läuft er über
/// `UNUserNotificationCenter` (`LocalNotificationCenter`), Push ließe sich später als zweiter Weg ergänzen.
@MainActor
protocol NotificationDelivering: AnyObject {
    func authorization() async -> NotificationAuthorization
    /// Zeigt den iOS-Dialog. Nur aufrufen, wenn der Nutzer es im Kontext selbst ausgelöst hat.
    func requestAuthorization() async -> Bool
    func deliver(_ notification: AppNotification) async
    /// Plant die Zustellung in `delay` Sekunden; kommt auch bei geschlossener App. Gleiche ID ersetzt die Planung.
    func schedule(_ notification: AppNotification, after delay: TimeInterval) async
    func withdraw(_ ids: [String]) async
    /// Wird mit der Vorgangs-ID aufgerufen, wenn der Nutzer eine Benachrichtigung antippt.
    var onTap: ((String) -> Void)? { get set }
}

/// Verbindet Regeln, Voreinstellungen und Zustellweg. Kennt `AppState` nicht (testbar mit einem Mock): der
/// Aufrufer reicht Alarme, Düngezustand und Verbindung herein (`NotificationHost`).
@MainActor
@Observable
final class NotificationCoordinator {
    private(set) var prefs: NotificationPrefs
    private(set) var authorization: NotificationAuthorization = .notDetermined

    @ObservationIgnored private let center: any NotificationDelivering
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var delivered: Set<String>
    @ObservationIgnored private var reminders: [String: NotificationReminder]
    @ObservationIgnored private var offlineSince: Date?
    /// Wird vom Host gesetzt: Antippen einer Meldung öffnet die passende Stelle.
    @ObservationIgnored var open: ((MessageDestination) -> Void)? {
        didSet { if let target = waitingTarget, let open { waitingTarget = nil; open(target) } }
    }
    /// Kaltstart: Das Antippen kann ankommen, bevor `open` gesetzt ist.
    @ObservationIgnored private var waitingTarget: MessageDestination?

    init(center: any NotificationDelivering, defaults: UserDefaults = .standard) {
        self.center = center
        self.defaults = defaults
        prefs = NotificationRules.loadPrefs(from: defaults)
        delivered = NotificationRules.loadDelivered(from: defaults)
        reminders = NotificationRules.loadReminders(from: defaults)
        self.center.onTap = { [weak self] id in self?.handleTap(id: id) }
    }

    /// Antippen einer Benachrichtigung (Vorgangs-ID aus `userInfo`).
    func handleTap(id: String) {
        let target = NotificationRules.destination(forID: id)
        if let open { open(target) } else { waitingTarget = target }
    }

    func refreshAuthorization() async {
        authorization = await center.authorization()
    }

    /// Hauptschalter. Beim Einschalten, und nur dann, fragt iOS nach der Erlaubnis. `false` = nicht erlaubt,
    /// der Schalter bleibt aus (die App läuft ohne Mitteilungen voll weiter).
    func setEnabled(_ on: Bool) async -> Bool {
        guard on else { update { $0.enabled = false }; return true }
        await refreshAuthorization()
        if NotificationRules.shouldAskPermission(authorization, userRequested: true) {
            _ = await center.requestAuthorization()
            await refreshAuthorization()
        }
        guard authorization == .allowed else { update { $0.enabled = false }; return false }
        update { $0.enabled = true }
        return true
    }

    func update(_ change: (inout NotificationPrefs) -> Void) {
        change(&prefs)
        NotificationRules.savePrefs(prefs, to: defaults)
    }

    /// Gleicht die vorausgeplante Pausen-Erinnerung mit dem Gerät ab. Nur mit frischem Zustand aufrufen: Ohne
    /// Verbindung bleibt die Planung bestehen, denn das Gerät beendet die Pause trotzdem.
    func syncPause(paused: Bool, remaining: Int?, now: Date = Date()) async {
        await refreshAuthorization()
        let planned = defaults.object(forKey: NotificationRules.pauseEndKey) as? Date
        guard paused, NotificationRules.canDeliver(authorization, prefs: prefs) else {
            guard planned != nil else { return }
            defaults.removeObject(forKey: NotificationRules.pauseEndKey)
            await center.withdraw([NotificationRules.pauseReminderID])
            return
        }
        guard let remaining else { return }
        let end = now.addingTimeInterval(TimeInterval(remaining))
        if let planned, abs(end.timeIntervalSince(planned)) <= NotificationRules.pauseEndTolerance { return }
        let delay = remaining - NotificationRules.pauseReminderLead
        guard delay > 0 else { return }
        defaults.set(end, forKey: NotificationRules.pauseEndKey)
        await center.schedule(NotificationRules.pauseReminder, after: TimeInterval(delay))
    }

    /// Ein Durchlauf. `state` = `nil` heißt: noch keine Gerätedaten (Start). Dann bleiben die Merker der
    /// Alarme unangetastet (sonst gäbe es nach jedem Neustart doppelte Meldungen); nur „offline“ wird geprüft.
    func evaluate(alarms: [Alarm]?, autoDosing: AutoDosingState?, offline: Bool, now: Date = Date()) async {
        if !offline { offlineSince = nil } else if offlineSince == nil { offlineSince = now }
        await refreshAuthorization()
        guard NotificationRules.canDeliver(authorization, prefs: prefs) else { return }

        let snapshot = NotificationSnapshot(alarms: alarms ?? [], autoDosing: autoDosing, offlineSince: offlineSince, now: now,
                                            developer: AppMode.stored == .developer)
        let inScope: (String) -> Bool = alarms == nil ? { $0 == "deviceOffline" } : { _ in true }
        let active = NotificationRules.active(snapshot, prefs: prefs).filter { inScope($0.id) }
        let plan = NotificationRules.plan(active: active, delivered: delivered.filter(inScope))
        // Erinnerung nur für schon gemeldete Vorgänge; gleiche ID ersetzt die Meldung (nie zwei).
        let due = NotificationRules.dueReminders(active: active, reminders: reminders.filter { inScope($0.key) }, now: now)
        delivered = delivered.filter { !inScope($0) }.union(plan.delivered)
        NotificationRules.saveDelivered(delivered, to: defaults)
        let kept = reminders.filter { !inScope($0.key) }
        reminders = kept.merging(NotificationRules.updatedReminders(
            reminders.filter { inScope($0.key) }, active: active, sent: plan.send, reminded: due, now: now)) { a, _ in a }
        NotificationRules.saveReminders(reminders, to: defaults)

        if !plan.withdraw.isEmpty { await center.withdraw(plan.withdraw) }
        for notification in plan.send + due { await center.deliver(notification) }
    }
}
