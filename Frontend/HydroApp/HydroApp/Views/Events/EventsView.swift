import SwiftUI

/// Ereignisliste (Alarme, Dosierungen, Umschaltungen): `AppState.recentEvents` = letzte 7 Tage, neue Ereignisse
/// kommen live per WebSocket dazu. Nach Tagen gruppiert, neueste zuerst.
struct EventsView: View {
    @Environment(AppState.self) private var app

    /// Feste deutsche Darstellung, wie im Rest der App (die Oberfläche ist durchgehend Deutsch).
    private static let dayStyle = Date.FormatStyle(date: .complete, time: .omitted).locale(Locale(identifier: "de_DE"))

    var body: some View {
        Group {
            if app.recentEvents.isEmpty {
                if app.state == nil {
                    NoConnectionView()
                } else if app.eventsFailed {
                    list    // zeigt nur „Nicht geladen“
                } else if !app.hasAllEvents {
                    HerbsEmptyState(title: "Ereignisse werden geladen", message: "Die letzten 7 Tage sind noch nicht vollständig da.")
                } else {
                    HerbsEmptyState(title: "Keine Ereignisse", message: "In den letzten 7 Tagen ist nichts passiert.")
                }
            } else {
                list
            }
        }
        .background(HerbsColors.paper)
        .navigationTitle(AppSection.events.title)
    }

    private var list: some View {
        List {
            ForEach(EventRules.groupedByDay(app.recentEvents), id: \.day) { group in
                Section {
                    ForEach(group.events) { event in
                        EventRow(event: event)
                    }
                    .listRowBackground(HydroColors.card).foregroundStyle(HydroColors.ink)
                } header: {
                    HerbsSectionTitle(group.day.isDeviceTimeSet ? group.day.formatted(Self.dayStyle) : EventRules.noTimeTitle)
                }
            }
            if app.eventsFailed {
                EventsLoadNote(partial: !app.recentEvents.isEmpty)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
            }
        }
        .herbsForm()
    }
}

private struct EventRow: View {
    let event: DeviceEvent

    private var item: EventPresentation { EventRules.presentation(for: event) }

    private var tint: Color {
        switch item.tone {
        case .normal: HydroColors.inkSecondary
        case .info: HydroColors.water
        case .warning: HydroColors.sunText
        case .critical: HydroColors.alert
        case .good: HydroColors.green
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: item.symbol).foregroundStyle(tint).frame(minWidth: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.subheadline.weight(.semibold))
                if let detail = item.detail { Text(detail).font(.caption).foregroundStyle(HydroColors.inkSecondary) }
                Text(EventRules.timeText(event.tUtc, seconds: true)).font(.caption).foregroundStyle(HydroColors.inkSecondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
