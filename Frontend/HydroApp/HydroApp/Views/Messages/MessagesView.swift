import SwiftUI

/// „Meldungen“ für den Standardmodus: dieselben Ereignisse wie die Entwickleransicht (`AppState.recentEvents`,
/// letzte 7 Tage, live ergänzt), aber in Alltagssprache. Oben „Wichtig“ (ungelesene wichtige), darunter
/// „Weitere“ nach Tagen. Gelesen: Antippen, „Alles gelesen“ oder Verlassen des Tabs nach mindestens 1 s.
/// Texte: `MessageRules`, Gruppen und Zustand: `MessagesRules`.
struct MessagesView: View {
    @Environment(AppState.self) private var app
    @Environment(MessageReadStore.self) private var store
    @State private var appearedAt: Date?
    @State private var taps = 0

    private static let timeStyle = Date.FormatStyle(date: .omitted, time: .shortened).locale(Locale(identifier: "de_DE"))
    /// Mindestverweildauer, ab der das Verlassen des Tabs alles als gelesen markiert.
    private static let dwell: TimeInterval = 1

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
        .toolbar {
            if store.unreadCount(app.recentEvents) > 0 {
                ToolbarItem(placement: .automatic) {
                    Button("Alles gelesen") {
                        taps += 1
                        store.markAllRead(app.recentEvents)
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: taps)
        .onAppear {
            appearedAt = Date()
            store.prune(app.recentEvents)
        }
        .onDisappear {
            if let start = appearedAt, Date().timeIntervalSince(start) >= Self.dwell { store.markAllRead(app.recentEvents) }
            appearedAt = nil
        }
    }

    private var list: some View {
        let groups = MessagesRules.groups(app.recentEvents, state: store.state)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Wichtig").herbsCardTitleStyle().foregroundStyle(HydroColors.ink)
                        .accessibilityAddTraits(.isHeader)
                    HerbsCard(ornament: groups.important.isEmpty) {
                        if groups.important.isEmpty {
                            Label("Nichts Wichtiges offen", systemImage: "checkmark.circle.fill")
                                .font(.hydroLabel).foregroundStyle(HydroColors.green)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            rows(groups.important)
                        }
                    }
                }
                .staggeredAppear(index: 0)

                if !groups.others.isEmpty {
                    Text("Weitere").herbsCardTitleStyle().foregroundStyle(HydroColors.ink)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 4)
                }
                ForEach(Array(EventRules.groupedByDay(groups.others).enumerated()), id: \.element.day) { index, group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(MessageRules.dayTitle(group.day))
                            .font(.hydroLabel).foregroundStyle(HydroColors.inkSecondary)
                            .accessibilityAddTraits(.isHeader)
                        HerbsCard(ornament: false) { rows(group.events) }
                    }
                    .staggeredAppear(index: index + 1)
                }
            }
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
    }

    private func rows(_ events: [DeviceEvent]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                if index > 0 { Divider().padding(.vertical, 8) }
                MessageRow(event: event, time: event.tUtc.formatted(Self.timeStyle), unread: !store.isRead(event)) { open(event) }
            }
        }
    }

    /// Antippen: als gelesen markieren und, wenn es ein Ziel gibt, dorthin wechseln.
    private func open(_ event: DeviceEvent) {
        taps += 1
        store.markRead(event)
        if let target = MessagesRules.destination(of: event)?.section { app.selection = target }
    }
}

private struct MessageRow: View {
    let event: DeviceEvent
    let time: String
    let unread: Bool
    let action: () -> Void

    private var item: MessagePresentation { MessageRules.presentation(for: event) }
    private var severity: MessageSeverity { MessagesRules.severity(of: event) }
    private var hasTarget: Bool { MessagesRules.destination(of: event) != nil }

    /// Farbe nur als Zusatz: Symbol und Wort tragen die Dringlichkeit.
    private var tint: Color {
        switch severity {
        case .important: HydroColors.alert
        case .hint: HydroColors.sunText
        case .info: item.level == .good ? HydroColors.green : HydroColors.inkSecondary
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                // Typ als Symbol (Farbe nur Zusatz, das Wort steht im VoiceOver-Label); Punkt = ungelesen.
                Image(systemName: item.symbol)
                    .foregroundStyle(tint)
                    .frame(minWidth: 28)
                    .overlay(alignment: .topTrailing) {
                        if unread { Circle().fill(tint).frame(width: 8, height: 8).offset(x: 3, y: -2) }
                    }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    AdaptiveStack(spacing: 8) {
                        Text(item.title).font(.hydroLabel).foregroundStyle(HydroColors.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(time).font(.subheadline.weight(.medium)).foregroundStyle(HydroColors.inkSecondary)
                    }
                    if let detail = item.detail {
                        Text(detail).font(.hydroBody).foregroundStyle(HydroColors.ink)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if hasTarget {
                    Image(systemName: "chevron.right")
                        .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(unread ? "Neu. " : "")\(severity.word): \(item.title). \(item.detail ?? "") Um \(time).")
        .accessibilityHint(hasTarget ? "Öffnet die passende Stelle" : "")
        .accessibilityAddTraits(hasTarget ? .isButton : [])
    }
}
