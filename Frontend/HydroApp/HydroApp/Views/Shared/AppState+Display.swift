import SwiftUI

extension AppState {
    /// Gesamtzustand für Start, Pflege, Meldungen und Einstellungen: überall mit denselben Angaben berechnet, sonst widersprechen sich
    /// die Seiten. `nil` = noch kein Zustand vom Gerät.
    var homeSummary: HomeSummary? {
        state.map {
            HomeRules.summary(state: $0, thresholds: settings?.thresholds, data: dataStatus, phGuard: settings?.phGuard, dosing: settings?.autoDosing,
                              schedules: settings?.schedules.circulation)
        }
    }

    /// Zeitzone des Geräts; ohne Angabe die des Telefons.
    var deviceTimeZone: TimeZone { settings.flatMap { TimeZone(identifier: $0.timezone) } ?? .current }
}

extension OpenURLAction {
    /// Öffnet die Systemeinstellungen: iOS die Seite dieser App, am Mac „Lokales Netzwerk“.
    func systemSettings() {
        #if os(iOS)
        let address = UIApplication.openSettingsURLString
        #else
        let address = "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork"
        #endif
        if let url = URL(string: address) { self(url) }
    }
}
