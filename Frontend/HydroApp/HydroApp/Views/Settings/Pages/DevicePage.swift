import SwiftUI

extension SettingsRules.FertilizerState {
    /// Name für die Gerätekarte; `nil` bei älteren Geräten ohne Quelle.
    var displayName: String? {
        switch self {
        case .none: nil
        case .factory(let name), .user(let name): name
        }
    }
}

/// Unterseite „Dein Herbs“ (C63): Name, Verbindung und Dünger auf einer Seite; im Entwicklermodus zusätzlich Technisches.
/// Ohne Geräteeinstellungen (erste Kopplung, Gerät nicht erreichbar) bleibt die Verbindung.
struct DevicePage: View {
    @Environment(AppState.self) private var app
    @Environment(SettingsModel.self) private var model
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard

    var body: some View {
        SettingsCards(intro: SettingsPage.device.intro) {
            if let settings = model.draft { nameCard(settings) }
            ConnectionCard()
            if let dosing = app.settings?.dosing ?? model.draft?.dosing { fertilizerCard(SettingsRules.fertilizerState(dosing)) }
            if appMode == .developer, let settings = model.draft { technicalCard(settings) }
        }
        .keyboardDoneButton()
        .settingsPage(SettingsPage.device.title, model: model)
    }

    private func nameCard(_ settings: DeviceSettings) -> some View {
        HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 10) {
                SettingsCardTitle("Name")
                TextField("Name deines Herbs", text: model.binding(\.deviceName, fallback: settings.deviceName))
                    .herbsField()
                    .accessibilityLabel("Name deines Herbs")
                    .autocorrectionDisabled()
            }
        }
    }

    /// Nur Anzeige; das Einmessen liegt im Entwicklermodus unter „Dosierung“. Ältere Geräte ohne Quelle (v1.3) zeigen nichts.
    @ViewBuilder private func fertilizerCard(_ state: SettingsRules.FertilizerState) -> some View {
        switch state {
        case .none: EmptyView()
        case .factory(let name): fertilizerCard(name, "Ab Werk eingestellt. Du musst nichts einmessen.")
        case .user(let name): fertilizerCard(name, "Eigener Dünger. Dein Herbs düngt mit deiner Messung.")
        }
    }

    private func fertilizerCard(_ name: String, _ detail: String) -> some View {
        HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 4) {
                SettingsCardTitle("Dünger")
                Text(name)
                Text(detail).font(.subheadline).foregroundStyle(HydroColors.inkSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func technicalCard(_ settings: DeviceSettings) -> some View {
        HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 10) {
                SettingsCardTitle("Technik")
                row("Zeitzone", settings.timezone)
                row("Aufzeichnung", "alle \(settings.logging.intervalS) s")
                if let info = app.deviceInfo {
                    row("Gerätekennung", info.deviceId)
                    row("Firmware", info.firmwareVersion)
                }
                Text("Zeitzone und Aufzeichnungsintervall ändert nur das Gerät selbst. WLAN-Zugang und PIN lassen sich nicht über die App ändern.")
                    .font(.footnote).foregroundStyle(HydroColors.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        AdaptiveStack(spacing: 2) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            Text(value).foregroundStyle(HydroColors.inkSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Titel einer Karte ohne Ampel.
struct SettingsCardTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.herbsTitle).foregroundStyle(HydroColors.ink).accessibilityAddTraits(.isHeader)
    }
}
