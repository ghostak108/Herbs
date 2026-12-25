import SwiftUI

/// Unterseite „App und Datenschutz“: Datenschutz, Vibrieren, Entwicklermodus und (nur dort) Füllstandsanzeige und Designvorschau.
/// Alles gilt nur für diese App (`@AppStorage`). Was der Entwicklermodus ergänzt, steht unter seinem Schalter, damit nichts verrutscht.
struct DisplayPage: View {
    @Environment(SettingsModel.self) private var model
    @AppStorage("levelDisplayMode") private var levelMode: LevelDisplayMode = .switchOnly
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard
    @AppStorage(AppMode.noticeShownKey) private var developerNoticeShown = false
    @AppStorage(HerbsHaptic.storageKey) private var hapticsEnabled = true
    @State private var showDeveloperNotice = false

    var body: some View {
        SettingsCards(intro: SettingsPage.display.intro) {
            HerbsCard(ornament: false) {
                NavigationLink { PrivacyView() } label: { CardRow(title: "Datenschutz", symbol: "hand.raised") }
                    .buttonStyle(.plain).padding(.vertical, -8)
            }
            #if os(iOS)
            hapticsCard
            #endif
            modeCard
            if appMode == .developer { displayCard }
        }
        .settingsPage("App", model: model)     // „App und Datenschutz“ wäre bei größter Schrift abgeschnitten
    }

    /// Schalter für den Entwicklermodus. Beim ersten Einschalten kommt einmalig ein Hinweis.
    private var modeCard: some View {
        toggleCard("Entwicklermodus",
                   "Für Technikfreunde: zeigt zusätzliche Daten und Funktionen. Die Sicherheitsgrenzen des Geräts bleiben unverändert.",
                   isOn: Binding(
                    get: { appMode == .developer },
                    set: { on in
                        if on && !developerNoticeShown { showDeveloperNotice = true } else { appMode = on ? .developer : .standard }
                    }))
        .alert("Entwicklermodus einschalten?", isPresented: $showDeveloperNotice) {
            Button("Einschalten") {
                developerNoticeShown = true
                appMode = .developer
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Für Technikfreunde: Falsche Werte können die Pflanzen schädigen.")
        }
    }

    /// In beiden Modi, nur iOS: Der Mac hat diese Rückmeldungen nicht.
    private var hapticsCard: some View {
        toggleCard("Vibrieren", "Kurzes Vibrieren beim Auswählen und nach einer Aktion.", isOn: $hapticsEnabled)
    }

    private func toggleCard(_ title: String, _ detail: String, isOn: Binding<Bool>) -> some View {
        HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 4) {
                HerbsToggleRow(isOn: isOn) { Text(title) }
                Text(detail).font(.footnote).foregroundStyle(HydroColors.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, -4)
        }
    }

    private var displayCard: some View {
        HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Füllstand anzeigen als")
                PillPicker(label: "Füllstand anzeigen als", options: LevelDisplayMode.allCases, selection: $levelMode, title: \.title)
                Text("Temperaturen werden immer in °C angezeigt, weil das Gerät in °C misst. „OK / Niedrig“ passt, falls der Füllstand nur ein Schaltsensor ist.")
                    .font(.footnote).foregroundStyle(HydroColors.inkSecondary).fixedSize(horizontal: false, vertical: true)
                Divider()
                NavigationLink { DesignGallery() } label: { CardRow(title: "Designvorschau", symbol: "paintpalette") }
                    .buttonStyle(.plain).padding(.bottom, -8)
            }
        }
    }
}
