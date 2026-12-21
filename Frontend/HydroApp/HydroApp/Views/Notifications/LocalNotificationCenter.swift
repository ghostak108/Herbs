import Foundation
import UserNotifications

/// Lokaler Zustellweg über `UNUserNotificationCenter`. Kein Server, kein Developer Program nötig.
/// Grenze: iOS beendet die App im Hintergrund, geprüft wird nur, solange sie läuft. Alarm bei geschlossener
/// App braucht später Push (Entscheidung 24).
@MainActor
final class LocalNotificationCenter: NotificationDelivering {
    private let center = UNUserNotificationCenter.current()
    private let presenter = NotificationPresenter()

    var onTap: ((String) -> Void)? {
        get { presenter.onTap }
        set { presenter.onTap = newValue }
    }

    init() { center.delegate = presenter }

    func authorization() async -> NotificationAuthorization {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notDetermined
        case .denied: .denied
        default: .allowed // authorized, provisional, ephemeral
        }
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func deliver(_ notification: AppNotification) async {
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = notification.critical ? .default : nil
        // Ohne die Capability „Time Sensitive Notifications“ im Projekt (Xcode, macht Noah) fällt iOS still auf „aktiv“ zurück.
        content.interruptionLevel = notification.critical ? .timeSensitive : .active
        content.threadIdentifier = notification.kind.rawValue
        content.userInfo = ["id": notification.id]
        // Gleiche Kennung ersetzt die vorhandene Meldung: pro Vorgang nur eine.
        try? await center.add(UNNotificationRequest(identifier: notification.id, content: content, trigger: nil))
    }

    func withdraw(_ ids: [String]) async {
        center.removeDeliveredNotifications(withIdentifiers: ids)
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }
}

/// Bei geöffneter App diskret: nur in die Liste, kein Banner (die Meldungen und das Badge zeigen es ohnehin).
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    /// Nur auf dem Hauptthread gelesen und gesetzt.
    nonisolated(unsafe) var onTap: ((String) -> Void)?

    /// Antippen: die Vorgangs-ID aus `userInfo` öffnet die passende Stelle (Kaltstart eingeschlossen, der Delegate steht beim Start).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["id"] as? String else { return }
        await MainActor.run { onTap?(id) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.list]
    }
}
