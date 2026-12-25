import SwiftUI

/// Bearbeiten eines Zeitfensters der Tauchpumpe. Änderungen gehen in den Entwurf; gesichert wird in den Einstellungen.
struct CirculationScheduleForm: View {
    @Binding var schedule: CirculationSchedule
    let onDelete: () -> Void

    var body: some View {
        ScheduleScaffold(symbol: "drop.fill", enabled: $schedule.enabled, days: $schedule.days,
                         footer: "Liegt „Bis“ vor „Von“, läuft die Pumpe über Mitternacht.",
                         warning: schedule.startLocal == schedule.endLocal ? "„Von“ und „Bis“ sind gleich. So lässt sich nicht sichern."
                             : schedule.days.isEmpty ? "Ohne Tag läuft die Pumpe nach diesem Eintrag nie." : nil,
                         deleteTitle: "Zeitfenster löschen", onDelete: onDelete) {
            TimeRow(title: "Von", symbol: "sunrise.fill", time: $schedule.startLocal)
            Divider()
            TimeRow(title: "Bis", symbol: "sunset.fill", time: $schedule.endLocal)
        }
        .navigationTitle("Zeitfenster")
    }
}

/// Bearbeiten einer Zeitplan-Dosierung.
struct DosingScheduleForm: View {
    @Binding var schedule: DosingSchedule
    let maxVolumeMl: Double
    let onDelete: () -> Void

    var body: some View {
        ScheduleScaffold(symbol: "leaf.fill", enabled: $schedule.enabled, days: $schedule.days,
                         footer: "Höchstens \(SettingsRules.number(maxVolumeMl)) ml je Dosierung. Das Gerät prüft jede Zeitplan-Dosierung beim Ausführen erneut.",
                         deleteTitle: "Dosierung löschen", onDelete: onDelete) {
            TimeRow(title: "Uhrzeit", symbol: "clock.fill", time: $schedule.timeLocal)
            Divider()
            Stepper(value: $schedule.volumeMl, in: SettingsRules.minVolumeMl...max(maxVolumeMl, SettingsRules.minVolumeMl), step: 0.1) {
                HStack(spacing: 8) {
                    Label { Text("Menge").foregroundStyle(HydroColors.ink) } icon: { Image(systemName: "drop.fill").foregroundStyle(HydroColors.brand) }
                    Spacer(minLength: 4)
                    Text("\(SettingsRules.number(schedule.volumeMl)) ml").monospacedDigit().foregroundStyle(HydroColors.inkSecondary)
                }
            }
            .frame(minHeight: 44)
        }
        .navigationTitle("Dosierung")
    }
}

/// Gemeinsames Gerüst beider Zeitplan-Formulare: Karte „aktiv“, Karte „Tage“, Karte mit Zeit/Menge, Fußzeile.
/// Das Ausschalten blendet die Karten nur ab (Deckkraft), nichts wird entfernt: Das Layout springt nie.
private struct ScheduleScaffold<Content: View>: View {
    let symbol: String
    @Binding var enabled: Bool
    @Binding var days: [Weekday]
    let footer: String
    var warning: String? = nil
    let deleteTitle: String
    let onDelete: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @State private var deletes = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HerbsCard(ornament: false) {
                    HerbsToggleRow(isOn: $enabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label { Text("Aktiv").herbsCardTitleStyle().foregroundStyle(HydroColors.ink) }
                                icon: { Image(systemName: symbol).foregroundStyle(HydroColors.brand) }
                            // Beide Texte liegen übereinander (einer unsichtbar): Die Höhe bleibt gleich, nichts springt.
                            ZStack(alignment: .leading) {
                                Text("Läuft nach Plan").opacity(enabled ? 1 : 0).accessibilityHidden(!enabled)
                                Text("Pausiert").opacity(enabled ? 0 : 1).accessibilityHidden(enabled)
                            }
                            .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                        }
                    }
                }
                Group {
                    HerbsCard(ornament: false) {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader("Tage", systemImage: "calendar")
                            WeekdayPills(days: $days)
                        }
                    }
                    HerbsCard(ornament: false) { VStack(alignment: .leading, spacing: 8) { content } }
                }
                .opacity(enabled ? 1 : 0.5)
                Text(footer).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
                if let warning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(HydroColors.alert)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
                }
                // Ohne Rückfrage: Der Eintrag verschwindet nur aus dem Entwurf, erst „Sichern“ schreibt ins Gerät.
                Button(role: .destructive) { deletes = true; dismiss() } label: {
                    Label(deleteTitle, systemImage: "trash").foregroundStyle(HydroColors.alert)
                }
                .buttonStyle(PillButtonStyle(kind: .secondary)).disabled(deletes)
            }
            .padding(16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(HerbsColors.paper.ignoresSafeArea())
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: enabled)
        .environment(\.timeZone, TimeZone(secondsFromGMT: 0) ?? .gmt)
        // Erst wenn die Seite weg ist: Ihre Felder sind an genau diese Zeile gebunden.
        .onDisappear { if deletes { onDelete() } }
    }
}

/// Zeile „Symbol, Name, Uhrzeit-Wähler“.
private struct TimeRow: View {
    let title: String
    let symbol: String
    @Binding var time: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        AdaptiveStack(spacing: 12) {      // größte Schrift: Uhrzeit unter dem Namen, sonst bricht „Von“ um
            Label { Text(title).foregroundStyle(HydroColors.ink) } icon: { Image(systemName: symbol).foregroundStyle(HydroColors.brand) }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            DatePicker(title, selection: timeBinding($time), displayedComponents: .hourAndMinute).labelsHidden()
        }
        .frame(minHeight: 44)
    }
}

/// „HH:mm“-Text als `Date` (in UTC, damit die Uhrzeit nicht mit der Zeitzone des Telefons wandert).
private func timeBinding(_ time: Binding<String>) -> Binding<Date> {
    Binding(get: { SettingsRules.date(fromTime: time.wrappedValue) },
            set: { time.wrappedValue = SettingsRules.time(from: $0) })
}

/// Sieben runde Tagesauswahl-Pillen Mo bis So (bei größter Schrift in zwei Reihen).
private struct WeekdayPills: View {
    @Binding var days: [Weekday]
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if typeSize.isAccessibilitySize {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) { pills }
            } else {
                HStack(spacing: 4) { pills }      // enger, damit jede Pille 44 pt breit ist
            }
            Text(SettingsRules.daysSummary(days)).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1).minimumScaleFactor(0.8)
                .contentTransition(.opacity)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: days)
        .hapticOnChange(days)
        .accessibilityElement(children: .contain)
    }

    private var pills: some View {
        ForEach(Weekday.week, id: \.self) { day in
            let on = days.contains(day)
            Button {
                var set = Set(days)
                if on { set.remove(day) } else { set.insert(day) }
                days = Weekday.week.filter(set.contains)
            } label: {
                Text(SettingsRules.shortName(day)).font(.callout.weight(.semibold)).minimumScaleFactor(0.7).lineLimit(1)
                    .foregroundStyle(on ? HydroColors.onAccent : HydroColors.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(on ? HydroColors.brand : HerbsColors.paper))
                    .overlay(Capsule().strokeBorder(HydroColors.inkSecondary.opacity(on ? 0 : 0.35)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            // Vorgelesen wird der ganze Tag, die Sprachsteuerung hört auch auf das sichtbare Kürzel.
            .accessibilityLabel(Self.fullName(day))
            .accessibilityInputLabels([SettingsRules.shortName(day), Self.fullName(day)])
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }

    private static func fullName(_ day: Weekday) -> String {
        switch day {
        case .mon: "Montag"
        case .tue: "Dienstag"
        case .wed: "Mittwoch"
        case .thu: "Donnerstag"
        case .fri: "Freitag"
        case .sat: "Samstag"
        case .sun: "Sonntag"
        case .unknown: "Unbekannter Tag"
        }
    }
}
