import SwiftUI

/// Bearbeiten eines Zeitfensters der Tauchpumpe. Änderungen gehen in den Entwurf; gesichert wird in den Einstellungen.
struct CirculationScheduleForm: View {
    @Binding var schedule: CirculationSchedule

    var body: some View {
        ScheduleScaffold(symbol: "drop.fill", enabled: $schedule.enabled, days: $schedule.days,
                         footer: "Liegt „Bis“ vor „Von“, läuft die Pumpe über Mitternacht.") {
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

    var body: some View {
        ScheduleScaffold(symbol: "leaf.fill", enabled: $schedule.enabled, days: $schedule.days,
                         footer: "Höchstens \(SettingsRules.number(maxVolumeMl)) ml je Dosierung. Das Gerät prüft jede Zeitplan-Dosierung beim Ausführen erneut.") {
            TimeRow(title: "Uhrzeit", symbol: "clock.fill", time: $schedule.timeLocal)
            Divider()
            Stepper(value: $schedule.volumeMl, in: SettingsRules.minVolumeMl...max(maxVolumeMl, SettingsRules.minVolumeMl), step: 0.1) {
                HStack(spacing: 8) {
                    Label { Text("Menge").foregroundStyle(HydroColors.ink) } icon: { Image(systemName: "drop.fill").foregroundStyle(HydroColors.green) }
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
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HerbsCard(ornament: false, accent: HydroColors.green) {
                    HerbsToggleRow(isOn: $enabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label { Text("Aktiv").herbsCardTitleStyle().foregroundStyle(HydroColors.ink) }
                                icon: { Image(systemName: symbol).foregroundStyle(HydroColors.green) }
                            // Beide Texte liegen übereinander (einer unsichtbar): Die Höhe bleibt gleich, nichts springt.
                            ZStack(alignment: .leading) {
                                Text("Läuft nach Plan").opacity(enabled ? 1 : 0).accessibilityHidden(!enabled)
                                Text("Pausiert").opacity(enabled ? 0 : 1).accessibilityHidden(enabled)
                            }
                            .font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                        }
                    }
                    .hapticOnChange(enabled)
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
            }
            .padding(16)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(HerbsColors.paper.ignoresSafeArea())
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: enabled)
        .environment(\.timeZone, TimeZone(secondsFromGMT: 0) ?? .gmt)
    }
}

/// Zeile „Symbol, Name, Uhrzeit-Wähler“.
private struct TimeRow: View {
    let title: String
    let symbol: String
    @Binding var time: String

    var body: some View {
        HStack(spacing: 12) {
            Label { Text(title).foregroundStyle(HydroColors.ink) } icon: { Image(systemName: symbol).foregroundStyle(HydroColors.green) }
            Spacer(minLength: 8)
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
                HStack(spacing: 6) { pills }
            }
            Text(SettingsRules.daysSummary(days)).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1).minimumScaleFactor(0.8)
                .contentTransition(.opacity)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: days)
        .sensoryFeedback(.selection, trigger: days)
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
                    .background(Capsule().fill(on ? HydroColors.green : HerbsColors.paper))
                    .overlay(Capsule().strokeBorder(HydroColors.inkSecondary.opacity(on ? 0 : 0.35)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}
