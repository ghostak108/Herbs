import SwiftUI

/// „Meldungen“ für den Standardmodus: dieselben Ereignisse wie die Entwickleransicht (`AppState.recentEvents`,
/// letzte 7 Tage, live ergänzt), aber in Alltagssprache und nach Tagen gruppiert. Texte: `MessageRules`.
struct MessagesView: View {
    @Environment(AppState.self) private var app

    private static let timeStyle = Date.FormatStyle(date: .omitted, time: .shortened).locale(Locale(identifier: "de_DE"))

    var body: some View {
        Group {
            if app.recentEvents.isEmpty {
                if app.state == nil {
                    NoConnectionView()
                } else {
                    HerbsEmptyState(title: "Keine Meldungen, alles ruhig", message: "In den letzten 7 Tagen ist nichts passiert.")
                }
            } else {
                list
            }
        }
        .background(HerbsColors.paper)
        .navigationTitle(AppSection.messages.title)
    }

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(Array(EventRules.groupedByDay(app.recentEvents).enumerated()), id: \.element.day) { index, group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(MessageRules.dayTitle(group.day))
                            .font(.herbsCardTitle).foregroundStyle(HydroColors.ink)
                            .accessibilityAddTraits(.isHeader)
                        HerbsCard {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(group.events.enumerated()), id: \.element.id) { index, event in
                                    if index > 0 { Divider().padding(.vertical, 10) }
                                    MessageRow(event: event, time: event.tUtc.formatted(Self.timeStyle))
                                }
                            }
                        }
                    }
                    .staggeredAppear(index: index)
                }
            }
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct MessageRow: View {
    let event: DeviceEvent
    let time: String

    private var item: MessagePresentation { MessageRules.presentation(for: event) }

    private var tint: Color {
        switch item.level {
        case .good: HydroColors.green
        case .notice: HydroColors.sunText
        case .action: HydroColors.alert
        case .unknown: HydroColors.inkSecondary
        }
    }

    /// Für VoiceOver: Dringlichkeit als Wort, nicht nur als Farbe.
    private var urgency: String {
        switch item.level {
        case .notice: "Hinweis: "
        case .action: "Wichtig: "
        default: ""
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: item.symbol)
                .foregroundStyle(tint)
                .frame(minWidth: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.hydroLabel).foregroundStyle(HydroColors.ink)
                if let detail = item.detail {
                    Text(detail).font(.hydroBody).foregroundStyle(HydroColors.ink)
                }
                Text(time).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(urgency)\(item.title). \(item.detail ?? "") Um \(time).")
    }
}
