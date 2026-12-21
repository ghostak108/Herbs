import SwiftUI

extension SettingsRules.FertilizerState {
    /// Name für die Hauptliste; `nil` bei älteren Geräten ohne Quelle.
    var displayName: String? {
        switch self {
        case .none: nil
        case .factory(let name), .user(let name): name
        }
    }
}

/// Unterseite „Dünger“ (nur Anzeige; die Kalibrierung liegt im Entwicklermodus unter „Dosierung“).
/// Nur bei Geräten mit Quelle (v1.3); ältere Geräte (nil) zeigen weder „Werk“ noch „Eigener Dünger“.
struct FertilizerPage: View {
    @Environment(AppState.self) private var app
    @Environment(SettingsModel.self) private var model

    var body: some View {
        HerbsForm {
            if let dosing = app.settings?.dosing ?? model.draft?.dosing { content(SettingsRules.fertilizerState(dosing)) }
        }
        .settingsPage(SettingsPage.fertilizer.title, model: model)
    }

    @ViewBuilder private func content(_ state: SettingsRules.FertilizerState) -> some View {
        switch state {
        case .none:
            EmptyView()
        case .factory(let name):
            fertilizerRow(title: name == SettingsRules.defaultFertilizerName ? "\(name) (Werkseinstellung)" : name,
                          detail: "Ab Werk eingestellt. Du musst nichts kalibrieren.", symbol: "leaf.fill")
        case .user(let name):
            fertilizerRow(title: name, detail: "Eigener Dünger. Das Gerät dosiert mit deiner Kalibrierung.", symbol: "flask.fill")
        }
    }

    private func fertilizerRow(title: String, detail: String, symbol: String) -> some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(HydroColors.ink)
                    Text(detail).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                }
            } icon: { Image(systemName: symbol).foregroundStyle(HydroColors.green) }
        }
    }
}
