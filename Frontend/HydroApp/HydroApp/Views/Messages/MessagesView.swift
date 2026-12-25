import SwiftUI

/// „Meldungen“ für den Standardmodus: dieselben Ereignisse wie die Entwickleransicht (`AppState.recentEvents`,
/// letzte 7 Tage, live ergänzt), aber in Alltagssprache. Oben die Karte mit dem, was gerade gilt; darunter der Zeitstrahl als
/// Kräuterstiel: jede gute Nachricht ein Blatt, Hinweise und Wichtiges mit eigenem Zeichen.
/// Gelesen: Antippen, „Alles gelesen“ oder Verlassen des Tabs nach mindestens 1 s. Es verschwindet nur der Punkt, nichts rückt.
/// Texte: `MessageRules`, Auswahl und Zustand: `MessagesRules`.
struct MessagesView: View {
    @Environment(AppState.self) private var app
    @Environment(MessageReadStore.self) private var store
    @State private var appearedAt: Date?
    @State private var taps = 0
    @State private var helpTopic: HelpTopic?
    /// Worum es oben gerade geht: Dieselbe Hilfe steht darunter nicht noch einmal.
    @State private var headTopic: HelpTopic?

    /// Mindestverweildauer, ab der das Verlassen des Tabs alles als gelesen markiert.
    private static let dwell: TimeInterval = 1

    var body: some View {
        let events = MessagesRules.listed(app.recentEvents)
        Group {
            // Reihenfolge wichtig: `app.state` nur ohne Meldungen lesen, sonst rechnete die ganze Liste bei jedem Messwert neu.
            if events.isEmpty, app.state == nil {
                NoConnectionView()
            } else {
                page(events)
            }
        }
        .background(HerbsColors.paper)
        .helpSheet($helpTopic)
        .navigationTitle(AppSection.messages.title)
        .toolbar {
            // Erst wenn alles geladen ist: „gelesen“ gilt bis zu einem Zeitpunkt und träfe sonst auch, was noch fehlt.
            if app.hasAllEvents, store.unreadCount(app.recentEvents) > 0 {
                ToolbarItem(placement: .automatic) {
                    Button("Alles gelesen") {
                        taps += 1
                        store.markAllRead(app.recentEvents)
                    }
                }
            }
        }
        .hapticOnChange(taps)
        .onAppear {
            appearedAt = Date()
            if app.hasAllEvents { store.prune(app.recentEvents) }
        }
        .onDisappear {
            if app.hasAllEvents, let start = appearedAt, Date().timeIntervalSince(start) >= Self.dwell { store.markAllRead(app.recentEvents) }
            appearedAt = nil
        }
    }

    private func page(_ events: [DeviceEvent]) -> some View {
        let days = EventRules.groupedByDay(events)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                PageIntro(text: "Das war zuletzt los.").padding(.bottom, 16)
                MessagesHeadCard(topic: $headTopic) { helpTopic = $0 }.padding(.bottom, 16).staggeredAppear(index: 0)
                ForEach(Array(days.enumerated()), id: \.element.day) { index, group in
                    StalkRow { dayTitle(group.day) } sign: { EmptyView() }
                    ForEach(group.events) { event in
                        let last = index == days.count - 1 && event.id == group.events.last?.id
                        MessageRow(event: event, unread: !store.isRead(event), last: last, headTopic: headTopic, open: { open(event) }, help: { helpTopic = $0 })
                    }
                }
                status(isEmpty: events.isEmpty)
            }
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
    }

    private func dayTitle(_ day: Date) -> some View {
        Text(MessageRules.dayTitle(day)).font(.herbsTitle).foregroundStyle(HydroColors.ink)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 18).padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }

    /// Unter dem Zeitstrahl: was am Laden noch fehlt oder warum er leer ist.
    @ViewBuilder private func status(isEmpty: Bool) -> some View {
        if app.eventsFailed {
            EventsLoadNote(partial: !isEmpty).padding(.top, isEmpty ? 0 : 20)
        } else if isEmpty {
            let text = app.hasAllEvents ? "In den letzten 7 Tagen ist nichts passiert."
                : app.connection == .disconnected ? "Die Meldungen kommen, sobald dein Herbs wieder da ist." : "Die letzten 7 Tage werden geladen."
            Text(text).font(.hydroBody).foregroundStyle(HydroColors.inkSecondary)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18)
        }
    }

    /// Antippen: als gelesen markieren und, wenn es ein Ziel gibt, dorthin wechseln.
    private func open(_ event: DeviceEvent) {
        store.markRead(event)
        if let target = MessagesRules.destination(of: event)?.section(for: .standard) {
            app.selection = target   // Haptik kommt vom Tab-Wechsel
        } else {
            taps += 1
        }
    }
}

/// Was gerade gilt. Eigene Ansicht, weil sie am Live-Zustand hängt: Sonst rechnete die ganze Liste bei jedem Messwert neu.
private struct MessagesHeadCard: View {
    @Binding var topic: HelpTopic?
    let help: (HelpTopic?) -> Void
    @Environment(AppState.self) private var app

    var body: some View {
        let head = MessagesRules.head(summary: app.homeSummary, data: app.dataStatus)
        content(head).onChange(of: helpTopic(head), initial: true) { _, new in topic = new }
    }

    @ViewBuilder private func content(_ head: MessagesHead?) -> some View {
        if let head {
            HeroCard(mood: head.mood) {
                VStack(alignment: .leading, spacing: 14) {
                    StatusHeader(title: head.title,
                                 status: .init(level: badgeLevel(head.level), word: head.word, rest: head.detail.map { " · " + $0 } ?? ""), titleLines: 3)
                    switch head.button {
                    case .help(let action):
                        Button(action.title, systemImage: "questionmark.circle") { help(helpTopic(head)) }.buttonStyle(PillButtonStyle())
                    case .go(let target):
                        Button(target.buttonTitle) { app.selection = target.section(for: .standard) }.buttonStyle(PillButtonStyle(kind: .soft))
                    case nil:
                        EmptyView()
                    }
                }
            }
        }
    }

    private func helpTopic(_ head: MessagesHead?) -> HelpTopic? {
        guard case .help(let action) = head?.button else { return nil }
        return switch action {
        case .alarmHelp(let code): .forAlarm(code)
        case .blockHelp(let reason): .forBlock(reason)
        case .resumePump, .choosePlan: nil
        }
    }
}

/// Ein Abschnitt des Kräuterstiels: Der Stiel ist Hintergrund und wächst mit der Zeile, so schließen die Abschnitte lückenlos an.
private struct StalkRow<Content: View, Sign: View>: View {
    /// Der Stiel endet am letzten Blatt.
    var last = false
    @ViewBuilder let content: Content
    @ViewBuilder let sign: Sign

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 56)
            .background(alignment: .topLeading) {
                Rectangle().fill(HydroColors.green).frame(width: 2).frame(maxHeight: last ? 26 : .infinity)
                    .padding(.vertical, last ? 0 : -1).padding(.leading, 13)
            }
            .overlay(alignment: .topLeading) { sign.accessibilityHidden(true) }
    }
}

private struct MessageLeaf: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var p = Path()
        herbsLeafPath(&p, rect: rect, base: CGPoint(x: 0.04, y: 0.86), tip: CGPoint(x: 0.96, y: 0.2), width: 0.42)
        return p
    }
}

/// Eine Meldung am Stiel.
private struct MessageRow: View {
    let event: DeviceEvent
    let unread: Bool
    let last: Bool
    let headTopic: HelpTopic?
    let open: () -> Void
    let help: (HelpTopic) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var item: MessagePresentation { MessageRules.presentation(for: event) }
    private var severity: MessageSeverity { MessagesRules.severity(of: event) }
    private var hasTarget: Bool { MessagesRules.destination(of: event) != nil }
    private var time: String { EventRules.timeText(event.tUtc) }

    /// Farbe nur als Zusatz: Zeichen und Wort tragen die Dringlichkeit.
    private var tint: Color {
        switch severity {
        case .important: HydroColors.alert
        case .hint: HydroColors.sunText
        case .info: HydroColors.green
        }
    }

    var body: some View {
        StalkRow(last: last) {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: open) { texts.padding(.vertical, 10).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    // Kein eigenes Element: Sonst ginge die Aktion des Knopfes verloren.
                    .accessibilityLabel("\(unread ? "Neu. " : "")\(severity.word): \(item.title). \(item.detail ?? "") \(event.tUtc.isDeviceTimeSet ? "Um " : "")\(time).")
                    .accessibilityHint(hasTarget ? "Öffnet die passende Stelle" : "")
                    .accessibilityInputLabels([item.title])
                // Eigener Knopf unter der Zeile (nicht darin). Markiert nichts als gelesen.
                if let topic = HelpTopic.forEvent(event), topic != headTopic {
                    Button { help(topic) } label: {
                        Label("Was tun?", systemImage: "questionmark.circle").font(.hydroLabel).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Was tun? \(item.title)")
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        } sign: {
            sign
        }
    }

    @ViewBuilder private var sign: some View {
        if severity == .info {
            MessageLeaf().fill(tint.opacity(0.25)).overlay(MessageLeaf().stroke(tint, lineWidth: 1.8))
                .frame(width: 30, height: 24)
                .overlay(alignment: .topTrailing) { dot.offset(x: 4, y: -2) }
                .offset(x: 15, y: 6)
        } else {
            Image(systemName: item.symbol).font(.system(size: 20)).foregroundStyle(tint)
                .frame(width: 28, height: 28).background(HerbsColors.paper, in: Circle())
                .overlay(alignment: .topTrailing) { dot.offset(x: 3, y: -2) }
                .offset(y: 7)
        }
    }

    /// Ungelesen; heller Rand trennt den Punkt vom Zeichen.
    @ViewBuilder private var dot: some View {
        if unread { Circle().fill(tint).frame(width: 10, height: 10).overlay(Circle().strokeBorder(HerbsColors.paper, lineWidth: 1.5)) }
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Größte Schriften: Uhrzeit unter dem Titel, sonst bliebe ihm zu wenig Breite.
            if typeSize.isAccessibilitySize {
                title
                timeText
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    title.frame(maxWidth: .infinity, alignment: .leading)
                    timeText
                    if hasTarget { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(HydroColors.inkSecondary) }
                }
            }
            if let detail = item.detail {
                Text(detail).font(.subheadline).foregroundStyle(HydroColors.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: some View {
        Text(item.title).font(.hydroLabel).foregroundStyle(HydroColors.ink).fixedSize(horizontal: false, vertical: true)
    }

    private var timeText: some View {
        Text(time).font(.subheadline).monospacedDigit().foregroundStyle(HydroColors.inkSecondary)
    }
}
