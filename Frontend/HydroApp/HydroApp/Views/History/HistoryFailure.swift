import SwiftUI

/// Kein einziges Diagramm ließ sich laden, in beiden Modi gleich: ohne Verbindung die graue Pflanze wie auf den anderen Seiten,
/// sonst eine ruhige Karte. Die technische Ursache steht nur im Entwicklermodus.
struct HistoryFailure: View {
    @Environment(AppState.self) private var app
    let model: HistoryModel
    /// Fehlertext für den Entwicklermodus, sonst `nil`.
    var cause: String?

    var body: some View {
        if app.lostContact {
            NoConnectionView(place: .inline)
        } else {
            HerbsCard(ornament: false) {
                VStack(alignment: .leading, spacing: 12) {
                    StatusLine(level: .neutral, text: "Verlauf nicht verfügbar")
                    Text(SimpleHistoryRules.failureText).font(.hydroBody).foregroundStyle(HydroColors.ink)
                    if let cause { Text(cause).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary) }
                    HistoryRetryButton(model: model)
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)     // nie größer als der Titel (C63)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct HistoryRetryButton: View {
    @Environment(AppState.self) private var app
    let model: HistoryModel

    var body: some View {
        Button("Erneut versuchen", systemImage: "arrow.clockwise") {
            Task { await model.retry(client: app.client, device: app.deviceEpoch, timeZone: app.deviceTimeZone) }
        }
        .buttonStyle(PillButtonStyle(kind: .soft))
    }
}

/// Ist das Gerät wieder da, lädt der Verlauf sofort nach, statt bis zu eine Minute lang den alten Fehler zu zeigen.
private struct ReloadOnContact: ViewModifier {
    @Environment(AppState.self) private var app
    let model: HistoryModel

    func body(content: Content) -> some View {
        content.onChange(of: app.lostContact) { _, lost in
            guard !lost, model.forgetFailures() else { return }
            Task { await model.load(client: app.client, device: app.deviceEpoch, timeZone: app.deviceTimeZone) }
        }
    }
}

extension View {
    func reloadsHistoryOnContact(_ model: HistoryModel) -> some View { modifier(ReloadOnContact(model: model)) }
}

private extension AppState {
    /// Getrennt oder ohne lesbare Werte. Nicht `dataStatus`: Das kurze Auffrischen nach der Rückkehr ließe die Ansicht flackern.
    var lostContact: Bool { connection == .disconnected || connection == .faulty }
}
