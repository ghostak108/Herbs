import SwiftUI

/// Unterseite „Mitteilungen“, in beiden Modi gleich. Die Grenzen stehen auf eigenen Seiten (`LimitsPage`, `DataLimitsPage`).
struct NotificationsPage: View {
    @Environment(SettingsModel.self) private var model
    @Environment(NotificationCoordinator.self) private var notifications: NotificationCoordinator?

    var body: some View {
        SettingsCards(intro: SettingsPage.notifications.intro) {
            if let notifications {
                HerbsCard(ornament: false) { NotificationSettingsRows(notifications: notifications) }
            }
            SettingsFootnote(NotificationRules.reachText)
            SettingsFootnote(NotificationRules.repeatText)
            SettingsFootnote("Die Mitteilungen gelten nur für dieses Gerät und sofort.")
        }
        .settingsPage(SettingsPage.notifications.title, model: model)
    }
}
