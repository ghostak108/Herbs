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
         "Einstellungen, deine Kräuter, Ansicht und gelesene Meldungen bleiben auf diesem Gerät. Der Zugang zu deinem Herbs liegt im Schlüsselbund, nur auf diesem Gerät. Die PIN speichert die App nie."),
        ("square.grid.2x2", "Widget",
         "Für das Widget legt die App den letzten Stand auf diesem Gerät ab: die Aussage, bis zu vier Werte und die Uhrzeit, nie deinen Zugang. Im Hintergrund fragt sie dein Herbs ab und zu im WLAN danach, wenn iOS es zulässt."),
        ("bell", "Mitteilungen entstehen hier",
         "Mitteilungen berechnet die App selbst auf diesem Gerät. Es läuft nichts über einen Push-Dienst."),
        ("location.slash", "Lokales Netzwerk",
         "iOS fragt, ob Herbs Geräte in deinem Netzwerk finden darf. Das wird nur gebraucht, um dein Herbs zu erreichen. Ohne die Freigabe erreicht die App dein Herbs nicht, dein Herbs läuft trotzdem weiter. Ändern kannst du sie in den iOS-Einstellungen.")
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
                                .accessibilityAddTraits(.isHeader)
                            Text(item.text)
                                .foregroundStyle(HydroColors.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                Text("Dies ist eine Kurzfassung und keine Rechtsberatung.")
                    .font(.footnote)
                    .foregroundStyle(HydroColors.inkSecondary)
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
