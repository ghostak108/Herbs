import SwiftUI

/// „Pflege“ für den Standardmodus: Wasser (ein Hauptknopf), Schalter „Automatisch düngen“ und eine Zeile für den Pumpen-Rhythmus, jede
/// folgenreiche Aktion mit verständlicher Bestätigung. Die Logik steckt in `CareRules` und `ControlModel` (dort getestet); die Prüfungen macht das Gerät.
struct CareView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        CareContent(app: app)
    }
}

private struct CareContent: View {
    @Environment(AppState.self) private var app
    @State private var model: ControlModel
    @State private var confirmOff = false
    @State private var showRhythms = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    init(app: AppState) {
        _model = State(initialValue: ControlModel(app: app))
    }

    var body: some View {
        // Die ScrollView steht immer; nur ihr Inhalt wechselt (sonst baut ein kurzes `state == nil` sie neu auf, die Position ginge verloren).
        ScrollView {
            VStack(spacing: 16) {
                if let state = app.state {
                    circulationCard(state.actuators.circulation).staggeredAppear(index: 0)
                    autoDosingCard(state).staggeredAppear(index: 1)
                    scheduleCard.staggeredAppear(index: 2)
                } else {
                    NoConnectionView()
                }
            }
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(HerbsColors.paper)
        .navigationTitle(AppSection.care.title)
        .feedbackOverlay(model.feedback, dismiss: { model.dismissFeedback() }) { CareFeedbackCard(feedback: $0) { model.dismissFeedback() } }
        .confirmationDialog("Pumpe ausschalten?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Pumpe ausschalten", role: .destructive) { Task { await model.setCirculation(.off, plainLanguage: true) } }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Dann wird das Wasser nicht mehr umgewälzt, bis du die Pumpe wieder einschaltest oder „Zurück zum Zeitplan“ wählst.")
        }
        .sheet(isPresented: $showRhythms) {
            RhythmSheet(current: (app.settings?.schedules.circulation).flatMap(ScheduleTemplate.matching), busy: model.isSending) { template in
                Task { await model.applyTemplate(template) }
            }
        }
    }

    // MARK: Wasserkreislauf

    private func circulationCard(_ circulation: Circulation) -> some View {
        let status = CareRules.circulationStatus(circulation)
        return HerbsCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader("Wasser", systemImage: "drop.fill")
                WaterFlow(running: circulation.on)
                StatusBadge(badgeLevel(status.level), status.headline)
                if let detail = status.detail { Text(detail).font(.hydroBody).foregroundStyle(HydroColors.ink) }
                // Alle halbe Minute neu rechnen, damit „Nächster Lauf in …“ nicht veraltet.
                TimelineView(.periodic(from: .now, by: 30)) { timeline in
                    if let hint = CareRules.scheduleHint(circulation: circulation, schedules: app.settings?.schedules.circulation ?? [],
                                                         now: timeline.date, timeZone: deviceTimeZone) {
                        Label(hint, systemImage: "clock")
                            .font(.hydroLabel).foregroundStyle(HydroColors.water)
                    }
                }
                // Ein Hauptknopf; Ausschalten und Dauerbetrieb liegen im Menü „Mehr“ (kein dauerhaft rotes Element).
                let actions = CareRules.waterActions(for: circulation.mode)
                BigButton(title(actions.primary, circulation), systemImage: actions.primary == .auto ? "clock.fill" : "play.fill", style: .water) {
                    Task { await model.setCirculation(actions.primary, plainLanguage: true) }
                }
                .disabled(model.isSending)
                Menu {
                    ForEach(actions.more, id: \.self) { mode in
                        if mode == .off {
                            Button(title(mode, circulation), systemImage: "stop.fill", role: .destructive) { confirmOff = true }
                        } else {
                            Button(title(mode, circulation), systemImage: "play.fill") { Task { await model.setCirculation(mode, plainLanguage: true) } }
                        }
                    }
                } label: {
                    Label("Mehr", systemImage: "ellipsis.circle")
                        .font(.hydroLabel).foregroundStyle(HydroColors.inkSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .disabled(model.isSending)
                .accessibilityLabel("Weitere Pumpen-Optionen")
            }
        }
    }

    /// Im Zeitplanbetrieb heißt „einschalten“: dauerhaft (läuft sie gerade, ist es sonst unklar, was der Knopf ändert).
    private func title(_ mode: CirculationSetMode, _ circulation: Circulation) -> String {
        switch mode {
        case .auto: "Zurück zum Zeitplan"
        case .off: "Pumpe ausschalten"
        case .on: circulation.mode == .auto && !circulation.on ? "Jetzt einschalten" : "Dauerhaft einschalten"
        }
    }

    // MARK: Automatisch düngen

    /// Kein manuelles Düngen im Standardmodus: Schalter (mit Titel) und **eine** Aussage, was das Gerät gerade tut.
    /// Ziel und Grenzen legt die Firmware fest (später die Pflanzenprofile); die App zeigt hier keine Zahlen dafür.
    private func autoDosingCard(_ state: DeviceState) -> some View {
        HerbsCard {
            VStack(alignment: .leading, spacing: 12) {
                if app.settings?.autoDosing != nil {
                    HerbsToggleRow(isOn: Binding(get: { app.settings?.autoDosing?.enabled ?? false },
                                                 set: { on in Task { await model.setAutoDosing(enabled: on) } })) {
                        HStack(spacing: 8) {
                            // Bei den größten Schriftgrößen bekommt der Titel die Breite (sonst bricht er neben Symbol und Schalter in Silben).
                            if !typeSize.isAccessibilitySize { Image(systemName: "leaf.fill").foregroundStyle(HydroColors.green).accessibilityHidden(true) }
                            Text("Automatisch düngen").font(.herbsCardTitle).foregroundStyle(HydroColors.ink)
                        }
                    }
                    .disabled(model.isSending)
                    .hapticOnChange(app.settings?.autoDosing?.enabled)
                    // Alle halbe Minute neu rechnen, damit „vor 12 Minuten“ und „nächste Messung“ nicht veralten.
                    TimelineView(.periodic(from: .now, by: 30)) { timeline in
                        autoDosingStatus(state.autoDosing, now: timeline.date)
                    }
                } else if app.settings == nil {
                    SectionHeader("Automatisch düngen", subtitle: "Die Einstellungen sind noch nicht geladen. Sobald sie da sind, kannst du das automatische Düngen einschalten.", systemImage: "leaf.fill")
                } else {
                    SectionHeader("Automatisch düngen", subtitle: "Dein Gerät kann noch nicht automatisch düngen. Dafür braucht es ein Update des Geräts.", systemImage: "leaf.fill")
                }
            }
        }
    }

    /// Aus: nur der Zweck in einem Satz (das Abzeichen „ist aus“ wäre eine Wiederholung des Schalters). Ein: Zustand und Einzelheiten.
    @ViewBuilder
    private func autoDosingStatus(_ auto: AutoDosingState?, now: Date) -> some View {
        if let text = AutoDosingRules.summary(auto, now: now, timeZone: deviceTimeZone), auto?.state != .off {
            // Tropfen nur, wenn gerade etwas passiert; sonst genügt das Zustandsabzeichen (Symbol + Wort + Farbe).
            let active = auto?.state == .waitingMix || auto?.state == .dosing
            VStack(alignment: .leading, spacing: 8) {
                if active {
                    Image(systemName: text.symbol)
                        .font(.largeTitle)
                        .foregroundStyle(badgeLevel(text.level).color)
                        .symbolEffect(.pulse, isActive: !reduceMotion)
                        .frame(width: 72, height: 72)
                        .background(HydroColors.green.opacity(0.12), in: Circle())
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
                StatusBadge(badgeLevel(text.level), text.title)
                if let detail = text.detail { Text(detail).font(.hydroBody).foregroundStyle(HydroColors.ink) }
                if let last = AutoDosingRules.lastDoseText(auto, now: now, timeZone: deviceTimeZone) {
                    Label(last, systemImage: "clock").font(.hydroLabel).foregroundStyle(HydroColors.inkSecondary)
                }
                if let today = AutoDosingRules.todayText(auto) {
                    Label(today, systemImage: "drop").font(.hydroLabel).foregroundStyle(HydroColors.inkSecondary)
                }
            }
        } else {
            Text("Das Gerät düngt von selbst, wenn die Nährstoffe knapp werden.").font(.hydroBody).foregroundStyle(HydroColors.inkSecondary)
        }
    }

    // MARK: Zeitplan

    private var deviceTimeZone: TimeZone {
        app.settings.flatMap { TimeZone(identifier: $0.timezone) } ?? .current
    }

    /// Eine Zeile „Rhythmus: …“; die Auswahl (mit Beschreibungen) liegt im Blatt `RhythmSheet`.
    private var scheduleCard: some View {
        let list = app.settings?.schedules.circulation
        let current = list.flatMap(ScheduleTemplate.matching)
        let value = list == nil ? "–" : (current?.listTitle ?? (list?.contains(where: \.enabled) == true ? "Eigener Zeitplan" : "Keiner"))
        return HerbsCard {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader("Zeitplan", systemImage: "clock.fill")
                Button { showRhythms = true } label: {
                    HStack(spacing: 12) {
                        (Text("Rhythmus: ").foregroundStyle(HydroColors.inkSecondary) + Text(value).fontWeight(.semibold).foregroundStyle(HydroColors.ink))
                            .font(.hydroBody)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right").foregroundStyle(HydroColors.inkSecondary).accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(app.settings == nil)
                .accessibilityHint("Öffnet die Auswahl")
                Text(scheduleCaption(list: list, current: current)).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
            }
        }
    }

    private func scheduleCaption(list: [CirculationSchedule]?, current: ScheduleTemplate?) -> String {
        guard let list else { return "Die Einstellungen sind noch nicht geladen." }
        if let current { return current.detail }
        if let cycle = list.first(where: \.enabled)?.cycle { return "Gerade läuft ein eigener Zeitplan. " + CareRules.rhythmText(cycle) }
        return list.contains(where: \.enabled) ? "Gerade läuft ein eigener Zeitplan." : "Gerade ist kein Zeitplan eingerichtet."
    }
}

/// Auswahl-Blatt für den Rhythmus: Beschreibungen stehen hier, die Pflege-Seite bleibt ruhig. Gewählt wird erst nach einer Bestätigung.
private struct RhythmSheet: View {
    let current: ScheduleTemplate?
    let busy: Bool
    let apply: (ScheduleTemplate) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var picked: ScheduleTemplate?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    group("Mit Pausen", note: "So läuft die Pumpe in Abständen, wie bei vielen Pflanztürmen üblich.", ScheduleTemplate.withBreaks)
                    group("Ohne Pause", note: nil, ScheduleTemplate.withoutBreaks)
                    Text("Die Zeiten sind Startwerte zum Ausprobieren. Beobachte deine Pflanzen und wähle, was ihnen guttut.")
                        .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                }
                .padding()
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(HerbsColors.paper)
            .navigationTitle("Rhythmus")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .confirmationDialog("Zeitplan „\(picked?.title ?? "")“ verwenden?", isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } }),
                                titleVisibility: .visible, presenting: picked) { template in
                Button("Zeitplan „\(template.title)“ verwenden") { apply(template); dismiss() }
                Button("Abbrechen", role: .cancel) {}
            } message: { template in
                Text("\(template.detail) Der bisherige Zeitplan der Pumpe wird ersetzt.")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func group(_ title: String, note: String?, _ templates: [ScheduleTemplate]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.herbsCardTitle).foregroundStyle(HydroColors.ink).accessibilityAddTraits(.isHeader)
            if let note { Text(note).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary) }
            ForEach(templates) { row($0) }
        }
    }

    private func row(_ template: ScheduleTemplate) -> some View {
        let selected = current == template
        return Button { picked = template } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: template.symbol).foregroundStyle(HydroColors.green).frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(template.listTitle).font(.hydroBody).fontWeight(.semibold).foregroundStyle(HydroColors.ink)
                    Text(template.detail).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(HydroColors.green).accessibilityLabel("Gerade aktiv") }
            }
            .padding(14)
            .frame(minHeight: 44)
            .background(HydroColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(selected ? HydroColors.green : HydroColors.inkSecondary.opacity(0.25), lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        // Die aktive Vorlage bleibt in voller Farbe lesbar (kein „ausgegraut“), reagiert aber nicht.
        .allowsHitTesting(!selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Rückmeldung nach einer Aktion: Symbol + Wort + Farbe, mit großer Schließen-Fläche. Bei den großen
/// Barrierefreiheits-Schriftgrößen steht der Text über die volle Breite und „Schließen“ als Knopf darunter
/// (sonst bliebe zwischen Symbol und Kreuz nur eine schmale Spalte).
private struct CareFeedbackCard: View {
    let feedback: ControlFeedback
    let dismiss: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var isSuccess: Bool { feedback.kind == .success }

    private var icon: some View {
        Image(systemName: isSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .foregroundStyle(isSuccess ? HydroColors.green : HydroColors.alert)
            .accessibilityHidden(true)
    }

    private var text: some View {
        Text(feedback.text).font(.hydroBody).foregroundStyle(HydroColors.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        HerbsCard(ornament: false) {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 10) { icon; text }
                    BigButton("Schließen", systemImage: "xmark", style: .secondary, action: dismiss)
                }
            } else {
                // Mittig ausgerichtet: bei einzeiligem Text sitzt das „×“ so auf Höhe der Textmitte.
                HStack(alignment: .center, spacing: 10) {
                    icon
                    text
                    Button(action: dismiss) {
                        Image(systemName: "xmark").frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(HydroColors.inkSecondary)
                    .accessibilityLabel("Meldung schließen")
                }
            }
        }
        // Feine Kontur: Die Karte schwebt über dem Inhalt und braucht im Dunkelmodus eine sichtbare Kante.
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(HydroColors.inkSecondary.opacity(0.3)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isSuccess ? "Erledigt: \(feedback.text)" : "Das hat nicht geklappt: \(feedback.text)")
    }
}
