import SwiftUI

/// Entwicklermodus, Unterseite „Zeitpläne“: Tauchpumpe und Dosierung (freie Zeitpläne gehören nicht zum Standardbetrieb).
struct SchedulesPage: View {
    @Environment(SettingsModel.self) private var model

    var body: some View {
        HerbsForm {
            SettingsStatusSection()
            if let s = model.draft {
                circulationScheduleSection(s)
                dosingScheduleSection(s)
            }
        }
        .settingsPage(SettingsPage.schedules.title, model: model)
    }

    private func circulationScheduleSection(_ s: DeviceSettings) -> some View {
        Section {
            ForEach(model.binding(\.schedules.circulation, fallback: s.schedules.circulation)) { $row in
                NavigationLink {
                    CirculationScheduleForm(schedule: $row) { [id = row.id] in
                        if let i = model.draft?.schedules.circulation.firstIndex(where: { $0.id == id }) { model.draft?.schedules.circulation.remove(at: i) }
                    }
                } label: {
                    ScheduleRowLabel(title: "\(row.startLocal) bis \(row.endLocal)", detail: [SettingsRules.daysSummary(row.days), SettingsRules.cycleSummary(row.cycle)].compactMap(\.self).joined(separator: " · "),
                                     enabled: row.enabled)
                }
            }
            .onDelete { model.draft?.schedules.circulation.remove(atOffsets: $0) }
            Button {
                if let list = model.draft?.schedules.circulation {
                    model.draft?.schedules.circulation.append(SettingsRules.newCirculationSchedule(existing: list))
                }
            } label: { Label("Zeitfenster hinzufügen", systemImage: "plus") }
            .disabled((model.draft?.schedules.circulation.count ?? 0) >= SettingsRules.maxScheduleRows)
            // Unter dem Knopf: Erscheint der Hinweis, verschiebt sich nichts Antippbares.
            if let warning = SettingsRules.circulationWarning(s.schedules.circulation) {
                Label(warning, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(HydroColors.sunText)
            }
        } header: {
            HerbsSectionTitle("Zeitplan Tauchpumpe")
        } footer: {
            Text("Zeiten gelten in der Zeitzone des Geräts (\(s.timezone)). Die Zeitpläne laufen im Gerät, auch wenn die App aus ist. Höchstens \(SettingsRules.maxScheduleRows) Einträge.")
                .foregroundStyle(HydroColors.inkSecondary)
        }
    }

    private func dosingScheduleSection(_ s: DeviceSettings) -> some View {
        let maxVolume = min(model.draft?.dosing.maxSingleMl ?? s.dosing.maxSingleMl, s.hardLimits.maxSingleMl)
        return Section {
            ForEach(model.binding(\.schedules.dosing, fallback: s.schedules.dosing)) { $row in
                NavigationLink {
                    DosingScheduleForm(schedule: $row, maxVolumeMl: maxVolume) { [id = row.id] in
                        if let i = model.draft?.schedules.dosing.firstIndex(where: { $0.id == id }) { model.draft?.schedules.dosing.remove(at: i) }
                    }
                } label: {
                    ScheduleRowLabel(title: "\(row.timeLocal) · \(SettingsRules.number(row.volumeMl)) ml", detail: SettingsRules.daysSummary(row.days), enabled: row.enabled)
                }
            }
            .onDelete { model.draft?.schedules.dosing.remove(atOffsets: $0) }
            Button {
                if let list = model.draft?.schedules.dosing {
                    let volume = min(1, maxVolume)
                    model.draft?.schedules.dosing.append(SettingsRules.newDosingSchedule(existing: list, volumeMl: volume))
                }
            } label: { Label("Dosierung hinzufügen", systemImage: "plus") }
            .disabled((model.draft?.schedules.dosing.count ?? 0) >= SettingsRules.maxScheduleRows)
        } header: {
            HerbsSectionTitle("Zeitplan Dosierung")
        } footer: {
            Text("Zeitplan-Dosierungen unterliegen denselben Prüfungen wie manuelle (Mengen, Stundenlimit, Abstand). Wird eine abgelehnt, steht das unter „Ereignisse“.")
                .foregroundStyle(HydroColors.inkSecondary)
        }
    }
}

private struct ScheduleRowLabel: View {
    let title: String
    let detail: String
    let enabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).monospacedDigit()
                if !enabled { Text("aus").font(.caption).foregroundStyle(HydroColors.inkSecondary) }
            }
            Text(detail).font(.caption).foregroundStyle(HydroColors.inkSecondary)
        }
        .accessibilityElement(children: .combine)
        .opacity(enabled ? 1 : 0.6)
    }
}
