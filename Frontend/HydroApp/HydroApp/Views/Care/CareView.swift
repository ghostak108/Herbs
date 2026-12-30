import SwiftUI

/// „Pflege“ für den Standardmodus, aufgebaut wie der Verlauf (C60): drei Karten mit Titel, Ampel und einem Satz. Wasser hat die Knöpfe,
/// Düngen und Zeitplan führen über eine leise Zeile zu ihrem Blatt. Die Sätze stehen in `CareRules` und `AutoDosingRules` (dort getestet);
/// die Prüfungen macht das Gerät.
struct CareView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        CareContent(app: app)
    }
}

private struct CareContent: View {
    @Environment(AppState.self) private var app
    @State private var model: ControlModel
    @State private var showRhythms = false
    @State private var showDosing = false
    @State private var help: HelpTopic?

    init(app: AppState) {
        _model = State(initialValue: ControlModel(app: app))
    }

    var body: some View {
        // Die ScrollView steht immer; nur ihr Inhalt wechselt (sonst baut ein kurzes `state == nil` sie neu auf, die Position ginge verloren).
        ScrollView {
            VStack(spacing: 16) {
                PageIntro(text: "So versorgt Herbs deine Kräuter.", notice: app.state == nil ? nil : HomeRules.notCurrent(app.dataStatus)?.headline)
                if let state = app.state {
                    // Alle halbe Minute neu rechnen, damit Restzeit, nächster Lauf und die Marke im Band nicht veralten.
                    TimelineView(.periodic(from: .now, by: 30)) { timeline in
                        WideColumns {
                            waterCard(state, now: timeline.date).staggeredAppear(index: 0)
                            dosingCard(state, now: timeline.date).staggeredAppear(index: 1)
                            planCard(state.actuators.circulation, now: timeline.date).staggeredAppear(index: 2).fullWidthInColumns()
                        }
                    }
                } else {
                    NoConnectionView(place: .inline)
                }
            }
            .padding()
            .frame(maxWidth: 1040)
            .frame(maxWidth: .infinity)
        }
        .background(HerbsColors.paper)
        .navigationTitle(AppSection.care.title)
        .hapticOnChange(model.quietSuccesses)   // Pumpe: nur nach eigener Bedienung, nicht bei Wechseln am Gerät
        // Solange das Düngen-Blatt offen ist, meldet es sich dort.
        .feedbackOverlay(showDosing ? nil : model.feedback, dismiss: { model.dismissFeedback() }) { CareFeedbackCard(feedback: $0) { model.dismissFeedback() } }
        .helpSheet($help)
        .sheet(isPresented: $showDosing) { DosingSheet(model: model).environment(app) }
        .sheet(isPresented: $showRhythms) {
            RhythmSheet(schedules: app.settings?.schedules.circulation ?? [], busy: model.isSending || !app.dataStatus.allowsSwitching) { template in
                Task { await model.applyTemplate(template) }
            }
        }
    }

    // MARK: Die drei Karten

    private var schedules: [CirculationSchedule] { app.settings?.schedules.circulation ?? [] }
    /// Nichts zu tun, auch sonst nirgends (ein fehlender Zeitplan zählt mit): nur dann sagt eine Karte „du musst nichts tun“.
    private var nothingToDo: Bool { [.good, .settling].contains(app.homeSummary?.level ?? .unknown) && schedules.contains(where: \.enabled) }

    private func waterCard(_ state: DeviceState, now: Date) -> some View {
        let circulation = state.actuators.circulation
        let unclear = CareRules.levelUnclear(state)
        let blocked = CareRules.switchOnBlocked(circulation)
        let actions = CareRules.waterActions(for: circulation.mode, running: circulation.on, blocked: blocked)
        let line = CareRules.waterLine(circulation: circulation, schedules: schedules, levelUnclear: unclear,
                                       calm: CareRules.runsItself(circulation: circulation, overall: app.homeSummary?.level ?? .unknown, data: app.dataStatus),
                                       data: app.dataStatus, receivedAt: app.lastDataAt, now: now, timeZone: app.deviceTimeZone)
        return CareCard(title: "Wasser", line: line, reserved: CareRules.reservedWater) {
            WaterButtons(content: .init(primary: actions.primary, more: actions.more, mode: circulation.mode), isSending: model.isSending, locked: !app.dataStatus.allowsSwitching,
                         showHelp: { help = blocked ? (unclear ? .levelSensor : .tankEmpty) : .failsafe },
                         send: { mode, seconds in Task { await model.setCirculation(mode, plainLanguage: true, pauseSeconds: seconds) } })
        }
    }

    private func dosingCard(_ state: DeviceState, now: Date) -> some View {
        let running = state.actuators.dosing.state == .running
        func line(dosing: Bool) -> CareLine {
            AutoDosingRules.line(state.autoDosing, settings: app.settings, calm: nothingToDo, dosing: dosing, data: app.dataStatus, now: now, timeZone: app.deviceTimeZone)
        }
        // Der Satz ohne laufende Pumpe hält seinen Platz frei: Beim Stoppen rückt sonst die Karte darunter.
        return CareCard(title: "Düngen", line: line(dosing: running),
                        reserved: [line(dosing: false)] + (app.settings?.autoDosing?.enabled == true ? AutoDosingRules.reservedLines : [])) {
            // Beide Plätze sind immer da, die Karte ändert ihre Höhe nicht. „Stoppen“ ist nie gesperrt (C04).
            ZStack {
                LinkRow(title: "Düngen einstellen") { showDosing = true }
                    .opacity(running ? 0 : 1).disabled(running).accessibilityHidden(running)
                Button { Task { await model.stopDosing(plainLanguage: true) } } label: { Label("Düngen stoppen", systemImage: "stop.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(PillButtonStyle(kind: .alert, compact: true))
                    .opacity(running ? 1 : 0).disabled(!running).accessibilityHidden(!running)
            }
        }
    }

    private func planCard(_ circulation: Circulation, now: Date) -> some View {
        let current = app.dataStatus == .current
        return CareCard(title: "Zeitplan", line: CareRules.planLine(circulation: circulation, schedules: app.settings?.schedules.circulation, data: app.dataStatus),
                        reserved: CareRules.reservedPlan(schedules)) {
            DayBand(runs: CirculationPlan.dayRuns(schedules, on: now, timeZone: app.deviceTimeZone), marks: CareRules.bandMarks(schedules),
                    now: CirculationPlan.dayFraction(now, timeZone: app.deviceTimeZone),
                    running: circulation.on && current, resting: !current || CareRules.planRests(circulation))
            LinkRow(title: "Rhythmus wählen") { showRhythms = true }.disabled(app.settings == nil || !app.dataStatus.allowsSwitching)
        }
    }
}

/// Karte der Pflege: Kopf wie im Verlauf (`StatusHeader`), darunter der eigene Inhalt.
private struct CareCard<Content: View>: View {
    let title: String
    let line: CareLine
    let reserved: [CareLine]
    @ViewBuilder let content: Content

    var body: some View {
        HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 12) {
                StatusHeader(title: title, status: .init(line), reserved: reserved.map { .init($0) })
                content
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)     // nebeneinander gleich hoch (`WideColumns`)
        }
        .accessibilityElement(children: .contain)
    }
}

/// Leise Zeile mit Pfeil am Fuß einer Karte, öffnet das Blatt dahinter.
private struct LinkRow: View {
    let title: String
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").foregroundStyle(HydroColors.inkSecondary).accessibilityHidden(true)
            }
            .font(.hydroLabel).foregroundStyle(HydroColors.ink)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, typeSize.isAccessibilitySize ? 0 : -8)     // die Tippfläche ist höher als die Schrift, erst die größten Schriften füllen sie
    }
}

/// Knöpfe der Karte „Wasser“. Die Beschriftung wechselt gemeinsam mit dem Satz darüber: erst aus, dann ein. Flächen und Höhe bleiben stehen.
private struct WaterButtons: View {
    struct Content: Equatable {
        var primary: CirculationSetMode?
        var more: [CirculationSetMode]
        var mode: CirculationMode
    }

    let content: Content
    let isSending: Bool
    /// Ohne Verbindung kommt kein Befehl an. „Was tun?“ bleibt offen.
    let locked: Bool
    let showHelp: () -> Void
    let send: (CirculationSetMode, Int?) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        SwapChange(value: content, key: { title($0) }) { shown, fade in buttons(shown, fade) }
    }

    /// Ein Hauptknopf und „Mehr“. Grün nur, wenn etwas zu tun ist; läuft alles nach Plan, bleibt der Knopf leise.
    /// Größte Schriften: untereinander, sonst bräche „Weiter gießen“ um und der Knopf wäre höher als „Pause“.
    private func buttons(_ shown: Content, _ fade: SwapFade) -> some View {
        AdaptiveStack(spacing: 10) {
            Button {
                guard !isSending else { return }
                if let primary = shown.primary { send(primary, nil) } else { showHelp() }
            } label: {
                HStack(spacing: 10) {
                    // Antwortet das Gerät nicht sofort, dreht sich hier der Kreisel; das Symbol hält den Platz.
                    Image(systemName: symbol(shown)).opacity(isSending ? 0 : 1)
                        .overlay { if isSending { ProgressView().tint(leads(shown) ? HydroColors.onAccent : HydroColors.ink) } }
                        .animation(isSending ? .easeIn(duration: 0.15).delay(0.3) : nil, value: isSending)
                        .accessibilityHidden(true)
                    Text(title(shown)).multilineTextAlignment(.center)
                }
                .modifier(fade)
            }
            .buttonStyle(PillButtonStyle(kind: leads(shown) ? .primary : .soft))
            .disabled(locked && shown.primary != nil)
            if !shown.more.isEmpty || shown.primary == .off { menu(shown).disabled(locked) }
        }
        // Kein `disabled`: Der Knopf würde bei jedem Tippen kurz ausbleichen.
        .allowsHitTesting(!isSending)
    }

    /// Gibt es etwas zu tun? Dann führt der Hauptknopf (grün).
    private func leads(_ shown: Content) -> Bool { shown.primary == nil || shown.primary == .auto }

    private func menu(_ shown: Content) -> some View {
        Menu {
            ForEach(shown.more, id: \.self) { mode in
                Button(moreTitle(mode, shown.mode), systemImage: mode == .auto ? "clock.fill" : mode == .off ? "pause.fill" : "play.fill") { send(mode, nil) }
            }
            if shown.primary == .off {
                ForEach(CareRules.longerPauseHours, id: \.self) { hours in
                    Button("\(hours) Stunden pausieren", systemImage: "pause.fill") { send(.off, hours * 3600) }
                }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "ellipsis").fontWeight(.bold)
                if typeSize.isAccessibilitySize { Text("Mehr") }
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(PillButtonStyle(kind: .soft, round: !typeSize.isAccessibilitySize))
        .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
        .accessibilityLabel("Mehr zur Pumpe")
        .accessibilityInputLabels(["Mehr", "Mehr zur Pumpe"])
    }

    private func moreTitle(_ mode: CirculationSetMode, _ current: CirculationMode) -> String {
        switch mode {
        case .auto: current == .off ? "Pause beenden" : "Zurück zum Zeitplan"
        case .off: "1 Stunde pausieren"
        case .on: "Dauerhaft einschalten"
        }
    }

    /// Dieselben Worte wie auf Start: „Weiter gießen“ (pausiert) und „Was tun?“ (kein Pumpenbefehl hilft).
    private func title(_ shown: Content) -> String {
        switch shown.primary {
        case nil: "Was tun?"
        case .auto: shown.mode == .off ? "Weiter gießen" : "Zurück zum Zeitplan"
        case .off: "Pause"
        case .on: "Einschalten"
        }
    }

    private func symbol(_ shown: Content) -> String {
        switch shown.primary {
        case nil: "questionmark.circle"
        case .auto: shown.mode == .off ? "play.fill" : "clock.fill"
        case .off: "pause.fill"
        case .on: "play.fill"
        }
    }
}

/// Blatt „Automatisch düngen“: Schalter und was das Gerät gerade tut. Kein manuelles Düngen im Standardmodus.
/// Ziel und Grenzen legt die Firmware fest (später die Pflanzenprofile); die App zeigt hier keine Zahlen dafür.
private struct DosingSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let model: ControlModel

    var body: some View {
        NavigationStack {
            ScrollView {
                HerbsCard(ornament: false) {
                    VStack(alignment: .leading, spacing: 12) { content }
                }
                .padding()
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(HerbsColors.paper)
            .feedbackOverlay(model.feedback, dismiss: { model.dismissFeedback() }) { CareFeedbackCard(feedback: $0) { model.dismissFeedback() } }
            .navigationTitle("Düngen")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #endif
    }

    @ViewBuilder private var content: some View {
        if app.settings?.autoDosing != nil {
            HerbsToggleRow(isOn: Binding(get: { app.settings?.autoDosing?.enabled ?? false },
                                         set: { on in Task { await model.setAutoDosing(enabled: on) } })) {
                Text("Automatisch düngen").herbsCardTitleStyle().foregroundStyle(HydroColors.ink)
            }
            .disabled(model.isSending || !app.dataStatus.allowsSwitching)
            // Alle halbe Minute neu rechnen, damit „vor 12 Minuten“ und „nächste Messung“ nicht veralten.
            TimelineView(.periodic(from: .now, by: 30)) { timeline in VStack(alignment: .leading, spacing: 12) {
                    status(app.state?.autoDosing, now: timeline.date)
                    if let note = AutoDosingRules.planNote(app.settings, now: timeline.date, timeZone: app.deviceTimeZone) {
                        Label(note, systemImage: "calendar").font(.hydroBody).foregroundStyle(HydroColors.ink)
                    }
                }
            }
        } else if app.settings == nil {
            SectionHeader("Automatisch düngen", subtitle: "Die Einstellungen sind noch nicht geladen. Sobald sie da sind, kannst du das automatische Düngen einschalten.")
        } else {
            SectionHeader("Automatisch düngen", subtitle: "Dein Gerät kann noch nicht automatisch düngen. Dafür braucht es ein Update des Geräts.")
        }
    }

    /// Aus: nur der Zweck in einem Satz (das Abzeichen „ist aus“ wäre eine Wiederholung des Schalters). Ein: Zustand und Einzelheiten.
    @ViewBuilder
    private func status(_ auto: AutoDosingState?, now: Date) -> some View {
        if let setup = AutoDosingRules.setupNotice(app.settings?.autoDosing) {
            VStack(alignment: .leading, spacing: 8) {
                StatusBadge(badgeLevel(setup.level), "Noch nicht eingerichtet")
                if let detail = setup.detail { Text(detail).font(.hydroBody).foregroundStyle(HydroColors.ink) }
            }
        } else if let text = AutoDosingRules.summary(auto, now: now, timeZone: app.deviceTimeZone), auto?.state != .off {
            // Tropfen nur, wenn gerade etwas passiert; sonst genügt das Zustandsabzeichen (Symbol + Wort + Farbe).
            let current = app.dataStatus == .current
            let level = HomeRules.shown(text.level, data: app.dataStatus)
            let active = current && (auto?.state == .waitingMix || auto?.state == .dosing)
            VStack(alignment: .leading, spacing: 8) {
                if active {
                    Image(systemName: text.symbol)
                        .font(.largeTitle)
                        .foregroundStyle(badgeLevel(level).color)
                        .symbolEffect(.pulse, options: .repeat(3), isActive: !reduceMotion)
                        .frame(width: 72, height: 72)
                        .background(HydroColors.green.opacity(0.12), in: Circle())
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
                StatusBadge(badgeLevel(level), current ? text.title : "Zuletzt: \(text.title)")
                if current, let detail = text.detail { Text(detail).font(.hydroBody).foregroundStyle(HydroColors.ink) }
                if let last = AutoDosingRules.lastDoseText(auto, now: now, timeZone: app.deviceTimeZone) {
                    Label(last, systemImage: "clock").font(.hydroLabel).foregroundStyle(HydroColors.inkSecondary)
                }
            }
        } else {
            Text(AutoDosingRules.purposeText(app.settings?.autoDosing)).font(.hydroBody).foregroundStyle(HydroColors.inkSecondary)
        }
    }
}

/// Auswahl-Blatt für den Rhythmus: Beschreibungen stehen hier, die Pflege-Seite bleibt ruhig. Ein Tipp wählt den Rhythmus; ein eigener Zeitplan wird erst nach Rückfrage ersetzt.
private struct RhythmSheet: View {
    let schedules: [CirculationSchedule]
    let busy: Bool
    let apply: (ScheduleTemplate) -> Void

    private var current: ScheduleTemplate? { ScheduleTemplate.matching(schedules) }
    /// Eigene Zeilen gingen beim Tippen ohne Weg zurück verloren: vorher fragen. Zwischen Vorlagen wechselt man frei.
    private var hasOwn: Bool { current == nil && !schedules.isEmpty }
    @State private var pending: ScheduleTemplate?
    @Environment(\.dynamicTypeSize) private var typeSize

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if hasOwn {
                        Text("Gerade gilt dein eigener Zeitplan." + (schedules.first(where: \.enabled)?.cycle.map { " " + CareRules.rhythmText($0) } ?? ""))
                            .font(.hydroBody).foregroundStyle(HydroColors.ink)
                    }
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
            .confirmationDialog("Eigenen Zeitplan ersetzen?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                                titleVisibility: .visible, presenting: pending) { template in
                Button("Durch „\(template.title)“ ersetzen", role: .destructive) { apply(template); dismiss() }
                Button("Abbrechen", role: .cancel) {}
            } message: { _ in
                Text(schedules.count == 1 ? "Dein eigener Eintrag geht verloren." : "Deine \(schedules.count) eigenen Einträge gehen verloren.")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func group(_ title: String, note: String?, _ templates: [ScheduleTemplate]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).herbsCardTitleStyle().foregroundStyle(HydroColors.ink).accessibilityAddTraits(.isHeader)
            if let note { Text(note).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary) }
            ForEach(templates) { row($0) }
        }
    }

    private func row(_ template: ScheduleTemplate) -> some View {
        let selected = current == template
        return Button { if hasOwn { pending = template } else { apply(template); dismiss() } } label: {
            HStack(alignment: .top, spacing: 12) {
                // Bei den größten Schriften ragte das Symbol über den Text (APPR-16) und nähme ihm die Breite.
                if !typeSize.isAccessibilitySize { Image(systemName: template.symbol).foregroundStyle(HydroColors.brand).frame(width: 28).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(template.listTitle).font(.hydroBody).fontWeight(.semibold).foregroundStyle(HydroColors.ink)
                    Text(template.detail).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(HydroColors.brand).accessibilityLabel("Gerade aktiv") }
            }
            .padding(14)
            .frame(minHeight: 44)
            .background(HydroColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(selected ? HydroColors.brand : HydroColors.inkSecondary.opacity(0.25), lineWidth: selected ? 2 : 1))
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
struct CareFeedbackCard: View {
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
                    Button("Schließen", systemImage: "xmark", action: dismiss).buttonStyle(PillButtonStyle(kind: .soft))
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
