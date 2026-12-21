import SwiftUI

/// Unterseite „Dein Herbs“: Name; im Entwicklermodus zusätzlich Zeitzone, Aufzeichnung, Kennung, Firmware.
struct DevicePage: View {
    @Environment(AppState.self) private var app
    @Environment(SettingsModel.self) private var model
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard

    var body: some View {
        HerbsForm {
            SettingsStatusSection()
            if let s = model.draft { deviceSection(s) }
        }
        .keyboardDoneButton()
        .settingsPage(SettingsPage.device.title, model: model)
    }

    private func deviceSection(_ s: DeviceSettings) -> some View {
        Section {
            TextField("Gerätename", text: model.binding(\.deviceName, fallback: s.deviceName))
                .autocorrectionDisabled()
            if appMode == .developer {
                LabeledContent("Zeitzone", value: s.timezone)
                LabeledContent("Aufzeichnung", value: "alle \(s.logging.intervalS) s")
                if let info = app.deviceInfo {
                    LabeledContent("Gerätekennung", value: info.deviceId)
                    LabeledContent("Firmware", value: info.firmwareVersion)
                }
            }
        } header: {
            HerbsSectionTitle(appMode == .developer ? "Gerät" : "Name deines Herbs")
        } footer: {
            if appMode == .developer {
                Text("Zeitzone und Aufzeichnungsintervall ändert nur das Gerät selbst. WLAN-Zugang und PIN lassen sich nicht über die App ändern.")
            }
        }
    }
}
