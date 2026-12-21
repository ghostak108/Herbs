import SwiftUI

/// Kurze Datenschutz-Seite, komplett offline (kein Link, kein Laden). Entwurf: der ausführliche Text steht in
/// `DATENSCHUTZ.md`; die endgültige Fassung und das Hosting liegen bei Noah.
struct PrivacyView: View {
    private let items: [(symbol: String, title: String, text: String)] = [
        ("wifi", "Nur dein WLAN",
         "Herbs spricht nur mit deinem Gerät im selben WLAN. Es gibt keinen Server von uns und keine Verbindung ins Internet."),
        ("person.crop.circle.badge.xmark", "Kein Konto, kein Tracking",
         "Du brauchst kein Konto. Es gibt keine Werbung, keine Auswertung deiner Nutzung und keine Fremd-Software in der App."),
        ("iphone", "Gespeichert auf diesem Gerät",
         "Einstellungen, Ansicht und gelesene Meldungen bleiben auf diesem Gerät. Das Zugriffs-Token für dein Herbs liegt im Schlüsselbund, nur auf diesem Gerät. Die PIN speichert die App nie."),
        ("bell", "Meldungen entstehen hier",
         "Benachrichtigungen berechnet die App selbst auf diesem Gerät. Es läuft nichts über einen Push-Dienst."),
        ("location.slash", "Lokales Netzwerk",
         "iOS fragt, ob Herbs Geräte in deinem Netzwerk finden darf. Das wird nur gebraucht, um dein Herbs zu erreichen. Du kannst die Freigabe in den iOS-Einstellungen ändern oder die Adresse selbst eintragen.")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(items, id: \.title) { item in
                    HerbsCard(ornament: false) {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(item.title, systemImage: item.symbol)
                                .herbsCardTitleStyle()
                                .foregroundStyle(HydroColors.ink)
                            Text(item.text)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                Text("Dies ist eine Kurzfassung und keine Rechtsberatung.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(HerbsColors.paper.ignoresSafeArea())
        .navigationTitle("Datenschutz")
        .fadeInOnAppear()
    }
}
