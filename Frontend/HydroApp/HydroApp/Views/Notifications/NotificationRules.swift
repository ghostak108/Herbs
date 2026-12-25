import Foundation

// Regeln für lokale Benachrichtigungen (Q6a). Reine Funktionen ohne UI und ohne Zustellweg: sie entscheiden nur,
// WELCHE Benachrichtigungen gerade gelten und welche davon neu hinausgehen. Texte und Arten kennen den Zustellweg
// nicht; lokal (`UNUserNotificationCenter`) und später Push nutzen dieselben `AppNotification`.
//
// Leitplanken (Apple HIG, Review 4.5.4): pro Vorgang genau EINE Benachrichtigung; keine Fehlermeldungen
// (Sensorfehler, SD, Uhrzeit) und keine vertraulichen Werte; Erinnerungen bleiben bestehen, bis die Ursache weg ist;
// `timeSensitive` nur für Kritisches.

/// Art einer Benachrichtigung (Q6b hängt je Art einen Schalter daran).
nonisolated enum NotificationKind: String, Codable, CaseIterable, Sendable, Hashable {
    case alarm, tankEmpty, dosingBlocked, deviceOffline
    /// Vorausgeplante Erinnerung vor dem Ende einer Pause; hängt nur am Hauptschalter, ohne eigenen Schalter.
    case pauseEnding
    /// Notbetrieb und kritische Alarme ohne Messwert (auch unbekannte): hängen nur am Hauptschalter.
    case safety

    /// Lässt sich nicht einzeln abschalten.
    var followsMainSwitchOnly: Bool { self == .safety || self == .pauseEnding }
}

/// Eine zustellbare Benachrichtigung. `id` ist die Vorgangs-ID: gleiche Ursache = gleiche ID = nur eine Meldung.
nonisolated struct AppNotification: Equatable, Sendable, Identifiable {
    var id: String
    var kind: NotificationKind
    var title: String
    var body: String
    /// Nur Kritisches darf Fokus-Modi durchbrechen (`timeSensitive`).
    var critical: Bool
    /// Wohin das Antippen führt (Q6b verdrahtet es).
    var destination: MessageDestination
}

/// Lokale Voreinstellungen. `enabled` ist der Hauptschalter (aus, bis Noah ihn im Kontext einschaltet).
nonisolated struct NotificationPrefs: Codable, Equatable, Sendable {
    var enabled = false
    var kinds: Set<NotificationKind> = Set(NotificationKind.allCases)
    var offlineMinutes = NotificationRules.defaultOfflineMinutes
}

/// Zustand der iOS-Erlaubnis, getrennt von UserNotifications, damit die Regeln ohne Framework testbar sind.
nonisolated enum NotificationAuthorization: Sendable, Equatable {
    case notDetermined, denied, allowed
}

/// Momentaufnahme dessen, was die Regeln brauchen.
nonisolated struct NotificationSnapshot: Sendable {
    var alarms: [Alarm]
    var autoDosing: AutoDosingState?
    /// Seit wann das Gerät nicht erreichbar ist (`nil` = erreichbar).
    var offlineSince: Date?
    var now: Date
    /// Fachwörter wie im Dashboard statt der Alltagssprache aus „Meldungen“.
    var developer = false
}

/// Ergebnis eines Durchlaufs.
nonisolated struct NotificationPlan: Equatable, Sendable {
    var send: [AppNotification]
    /// Vorgänge, deren Ursache weg ist: ausgelieferte Meldungen dazu zurücknehmen.
    var withdraw: [String]
    /// Neuer Merker „schon gemeldet“ (nur noch aktive Vorgänge).
    var delivered: Set<String>
}

/// Stand der Erinnerungen eines Vorgangs: wie viele schon hinausgingen und wann zuletzt eine Meldung kam.
nonisolated struct NotificationReminder: Codable, Equatable, Sendable {
    var count: Int
    var last: Date
}

nonisolated enum NotificationRules {
    static let defaultOfflineMinutes = 10
    /// Erinnerungen: Abstand und Obergrenze (nach dem ersten Öffnen der App bleiben sie bestehen).
    static let reminderInterval: TimeInterval = 30 * 60
    static let maxReminders = 3
    static let offlineMinuteChoices = [5, 10, 15, 30, 60]

    // MARK: Ende der Pause

    /// Vorlauf der Erinnerung vor dem Pausenende. Startwert, nicht am Gerät erprobt.
    static let pauseReminderLead = 10 * 60
    static let pauseReminderID = "pauseEnding"
    /// Kleinere Abweichungen des berechneten Endes (Laufzeit der Abfrage) planen nicht neu.
    static let pauseEndTolerance: TimeInterval = 30
    static let pauseEndKey = "notifications.pauseEnd"

    static let pauseReminder = AppNotification(
        id: pauseReminderID, kind: .pauseEnding, title: "Pause endet bald",
        // „Falls“: Hat ein anderes Gerät die Pause beendet, während die App zu war, kann sie die Erinnerung nicht zurücknehmen.
        body: "Falls die Pause noch läuft, schaltet sich die Pumpe in etwa \(pauseReminderLead / 60) Minuten wieder ein.",
        critical: false, destination: .care)

    // MARK: Reichweite

    /// Was Mitteilungen leisten und was nicht (der Kopfsatz der Seite sagt das Wichtigste, `SettingsPage.intro`): ohne Push (Entscheidung 24) prüft nur die geöffnete App.
    static let reachText = "Bei geschlossener App warnt dich Herbs noch nicht. Einzige Ausnahme: die Erinnerung, bevor eine Pause endet."
    static let repeatText = "Besteht die Ursache weiter, erinnert dich Herbs alle \(Int(reminderInterval) / 60) Minuten, höchstens \(maxReminders)-mal. Das Notprogramm und dringende Warnungen meldet Herbs immer, wenn Mitteilungen an sind."

    // MARK: Ausschlüsse

    /// Fehler und Technik sind keine Benachrichtigung (HIG: keine Fehlermeldungen als Benachrichtigung).
    static func isErrorCode(_ code: String) -> Bool {
        code.hasPrefix("sensor_error:") || code == "sd_error" || code == "time_not_set"
    }

    // MARK: Auslöser

    /// Alle Benachrichtigungen, die jetzt gelten würden (ohne Entprellung, ohne Berechtigung).
    static func active(_ snapshot: NotificationSnapshot, prefs: NotificationPrefs) -> [AppNotification] {
        var result: [AppNotification] = []

        // Ein leerer Tank meldet oft zugleich „Füllstand zu niedrig“: dasselbe Ereignis, also nur „Tank leer“.
        let tankIsEmpty = snapshot.alarms.contains { $0.code == "level_empty" }
        for alarm in snapshot.alarms where !isErrorCode(alarm.code) {
            if tankIsEmpty, alarm.code != "level_empty", AlarmText.metric(of: alarm.code) == .levelPct { continue }
            if alarm.code == "level_empty" {
                result.append(AppNotification(
                    id: "tankEmpty", kind: .tankEmpty, title: "Tank leer",
                    body: "Bitte Wasser nachfüllen.", critical: true, destination: .care))
            } else if alarm.severity != .info {   // unbekannte Stufe: lieber melden als verschweigen
                let isSafety = alarm.code == "failsafe_active" || (alarm.severity == .critical && AlarmText.metric(of: alarm.code) == nil)
                result.append(AppNotification(
                    id: "alarm:\(alarm.code)", kind: isSafety ? .safety : .alarm, title: alarmTitle(alarm, developer: snapshot.developer),
                    body: "Öffne Herbs für Details.", critical: alarm.severity == .critical,
                    destination: destination(forID: "alarm:\(alarm.code)")))
            }
        }

        if let dosing = snapshot.autoDosing, dosing.state == .blocked, let reason = dosing.reason, notifiesBlock(reason) {
            result.append(AppNotification(
                id: "dosingBlocked:\(reason.rawValue)", kind: .dosingBlocked, title: "Düngen pausiert",
                body: "Herbs düngt gerade nicht. Öffne die App, um zu sehen, warum.", critical: false, destination: .care))
        }

        if let since = snapshot.offlineSince, snapshot.now.timeIntervalSince(since) >= Double(prefs.offlineMinutes) * 60 {
            result.append(AppNotification(
                id: "deviceOffline", kind: .deviceOffline, title: "Herbs nicht erreichbar",
                body: "Seit über \(prefs.offlineMinutes) Minuten keine Verbindung. Prüfe WLAN und Strom.",
                critical: false, destination: .home))
        }

        return result.filter { $0.kind.followsMainSwitchOnly || prefs.kinds.contains($0.kind) }
    }

    /// Titel ohne Zahlen: unbekannte Codes bekommen einen allgemeinen Text statt des Rohcodes.
    static func alarmTitle(_ alarm: Alarm, developer: Bool) -> String {
        let title = AlarmText.title(for: alarm.code)
        return title.hasPrefix("Warnung des Geräts") ? "Herbs meldet eine Warnung"
            : developer ? title : MessageRules.alarmTitle(alarm.code, critical: alarm.severity == .critical)
    }

    /// Sperrgründe, die Aufmerksamkeit brauchen. Nicht: Fehler (Sensor, veraltet), Doppelungen (Alarm, Tank leer)
    /// und Routine (Mindestabstand, Tagesgrenze).
    static func notifiesBlock(_ reason: AutoDosingBlockReason) -> Bool {
        switch reason {
        case .pumpOff, .notCalibrated, .outOfRange, .phOutOfRange, .unknown: true
        case .sensorError, .staleValue, .alarmActive, .tankEmpty, .rateLimit, .dailyLimit, .wifiLost: false
        }
    }

    // MARK: Entprellung („eine Benachrichtigung pro Vorgang“)

    /// Vergleicht die aktiven Vorgänge mit dem Merker: neue gehen hinaus, erledigte werden zurückgenommen und
    /// vergessen (kehrt die Ursache wieder, gibt es wieder eine Meldung).
    static func plan(active: [AppNotification], delivered: Set<String>) -> NotificationPlan {
        let activeIDs = Set(active.map(\.id))
        let send = active.filter { !delivered.contains($0.id) }
        let withdraw = delivered.subtracting(activeIDs).sorted()
        return NotificationPlan(send: send, withdraw: withdraw, delivered: delivered.intersection(activeIDs).union(send.map(\.id)))
    }

    // MARK: Erinnerungen (begrenzt, bis die Ursache weg ist)

    /// Vorgänge, die jetzt erneut erinnert werden: noch aktiv, Abstand erreicht, Obergrenze nicht erreicht.
    static func dueReminders(active: [AppNotification], reminders: [String: NotificationReminder], now: Date) -> [AppNotification] {
        active.filter { item in
            guard let r = reminders[item.id] else { return false }
            return r.count < maxReminders && now.timeIntervalSince(r.last) >= reminderInterval
        }
    }

    /// Neuer Stand: erledigte Vorgänge verschwinden (kehrt die Ursache wieder, beginnt es von vorn), neu
    /// gemeldete starten bei 0, erinnerte zählen hoch.
    static func updatedReminders(_ reminders: [String: NotificationReminder], active: [AppNotification],
                                 sent: [AppNotification], reminded: [AppNotification], now: Date) -> [String: NotificationReminder] {
        let activeIDs = Set(active.map(\.id))
        var result = reminders.filter { activeIDs.contains($0.key) }
        for item in sent { result[item.id] = NotificationReminder(count: 0, last: now) }
        for item in reminded { result[item.id] = NotificationReminder(count: (result[item.id]?.count ?? 0) + 1, last: now) }
        return result
    }

    // MARK: Ziel beim Antippen

    /// Wohin das Antippen einer Benachrichtigung führt, allein aus der Vorgangs-ID (so steht sie in `userInfo`).
    static func destination(forID id: String) -> MessageDestination {
        if id == "tankEmpty" || id == pauseReminderID || id.hasPrefix("dosingBlocked") { return .care }
        guard id.hasPrefix("alarm:") else { return .home }
        switch AlarmText.metric(of: String(id.dropFirst("alarm:".count))) {
        case nil, .ph: return .home                    // Säuregrad: Karte mit Hinweis auf Start, kein einfacher Verlauf.
        case .levelPct, .waterLevelPct: return .care   // Tank: Der einfache Verlauf hat keine Füllstandskurve.
        default: return .history
        }
    }

    // MARK: Berechtigung

    /// Die iOS-Abfrage nur auf ausdrücklichen Wunsch im Kontext (Schalter), nie beim Start.
    static func shouldAskPermission(_ status: NotificationAuthorization, userRequested: Bool) -> Bool {
        userRequested && status == .notDetermined
    }

    /// Ausgeliefert wird nur mit Hauptschalter UND Erlaubnis; ohne beides läuft die App unverändert weiter.
    static func canDeliver(_ status: NotificationAuthorization, prefs: NotificationPrefs) -> Bool {
        prefs.enabled && status == .allowed
    }

    // MARK: Speichern (UserDefaults, getrennt testbar)

    static let prefsKey = "notifications.prefs"
    static let deliveredKey = "notifications.delivered"
    static let remindersKey = "notifications.reminders"

    static func loadReminders(from defaults: UserDefaults = .standard) -> [String: NotificationReminder] {
        guard let data = defaults.data(forKey: remindersKey),
              let value = try? JSONDecoder().decode([String: NotificationReminder].self, from: data) else { return [:] }
        return value
    }

    static func saveReminders(_ value: [String: NotificationReminder], to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: remindersKey) }
    }

    static func loadPrefs(from defaults: UserDefaults = .standard) -> NotificationPrefs {
        guard let data = defaults.data(forKey: prefsKey),
              let prefs = try? JSONDecoder().decode(NotificationPrefs.self, from: data) else { return NotificationPrefs() }
        return prefs
    }

    static func savePrefs(_ prefs: NotificationPrefs, to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(prefs) { defaults.set(data, forKey: prefsKey) }
    }

    static func loadDelivered(from defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: deliveredKey) ?? [])
    }

    static func saveDelivered(_ ids: Set<String>, to defaults: UserDefaults = .standard) {
        defaults.set(ids.sorted(), forKey: deliveredKey)
    }
}
