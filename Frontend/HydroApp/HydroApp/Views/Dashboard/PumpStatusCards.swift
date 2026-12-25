import SwiftUI

/// Status der Tauchpumpe (nur EIN/AUS, API.md Abschnitt 6).
struct CirculationCard: View {
    let circulation: Circulation
    /// `false`: nur der letzte Stand, deshalb nichts grün.
    var current = true

    private var level: TileLevel {
        switch (circulation.reason, circulation.mode) {
        case (.dryRunProtection, _): .critical
        case (_, .failsafe), (.failsafe, _): .warning
        default: .normal
        }
    }

    private var modeText: String {
        switch circulation.mode {
        case .auto: "Zeitplan"
        case .on: "dauerhaft an"
        case .off: "pausiert"
        case .failsafe: "Notprogramm"
        case .unknown: "unbekannter Modus"
        }
    }

    private var reasonText: String {
        switch circulation.reason {
        case .schedule: "laut Zeitplan"
        case .manual: "manuell geschaltet"
        case .failsafe: "Uhrzeit fehlt: 15 min an, 75 min aus"
        case .dryRunProtection: "Trockenlaufschutz: Tank leer oder Wasserstand unklar"
        case .dosing: "läuft zum Düngen und Durchmischen"
        case .unknown: "Grund unbekannt"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Tauchpumpe", systemImage: "arrow.triangle.2.circlepath")
                .font(.subheadline)
                .foregroundStyle(HydroColors.inkSecondary)
            HStack(spacing: 6) {
                Image(systemName: circulation.on ? "power.circle.fill" : "power.circle")
                    .foregroundStyle(circulation.on && current ? HydroColors.green : HydroColors.inkSecondary)
                Text(circulation.on ? "An" : "Aus")
                    .font(.system(.title2, design: .rounded, weight: .semibold))
            }
            Text("Modus: \(modeText)").font(.caption)
            Text(reasonText)
                .font(.caption)
                .foregroundStyle(level == .normal ? HydroColors.inkSecondary : level.color)
            Text(circulation.sinceUtc.isDeviceTimeSet ? "seit \(circulation.sinceUtc.formatted(date: .omitted, time: .shortened))" : "Beginn unbekannt")
                .font(.caption2)
                .foregroundStyle(HydroColors.inkSecondary)
        }
        .cardBackground(tint: level == .normal ? nil : level.color)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Tauchpumpe \(circulation.on ? "an" : "aus"), Modus \(modeText), \(reasonText)")
    }
}

/// Status der Düngerpumpe (Stepper) mit Stundenmenge gegen die Grenze aus den Einstellungen.
struct DosingCard: View {
    let dosing: Dosing
    var maxPerHourMl: Double?
    var current = true

    private var level: TileLevel {
        if dosing.state == .blocked || !dosing.calibrated { return .warning }
        return .normal
    }

    private var stateText: String {
        switch dosing.state {
        case .idle: "Bereit"
        case .running: "Läuft"
        case .blocked: "Gesperrt"
        case .unknown: "Unbekannt"
        }
    }

    private var stateSymbol: String {
        switch dosing.state {
        case .idle: "pause.circle"
        case .running: "play.circle.fill"
        case .blocked: "lock.circle.fill"
        case .unknown: "questionmark.circle"
        }
    }

    private func ml(_ value: Double) -> String { "\(MetricFormat.number(value, decimals: 1)) ml" }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Düngerpumpe", systemImage: "eyedropper.halffull")
                .font(.subheadline)
                .foregroundStyle(HydroColors.inkSecondary)
            HStack(spacing: 6) {
                Image(systemName: stateSymbol)
                    .foregroundStyle(dosing.state == .running && current ? HydroColors.green : (dosing.state == .blocked ? HydroColors.sunText : HydroColors.inkSecondary))
                Text(stateText)
                    .font(.system(.title2, design: .rounded, weight: .semibold))
            }
            if dosing.state == .running {
                Text("Rest: \(ml(dosing.remainingMl))").font(.caption)
            }
            if let maxPerHourMl {
                Text("Letzte Stunde: \(ml(dosing.dosedLastHourMl)) von \(ml(maxPerHourMl))").font(.caption)
            } else {
                Text("Letzte Stunde: \(ml(dosing.dosedLastHourMl))").font(.caption)
            }
            Text("Heute: \(ml(dosing.dosedTodayMl))").font(.caption).foregroundStyle(HydroColors.inkSecondary)
            if dosing.state == .blocked {
                Label("Stundenmenge erreicht", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(HydroColors.sunText)
            }
            if !dosing.calibrated {
                Label("nicht kalibriert", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(HydroColors.sunText)
            }
        }
        .cardBackground(tint: level == .normal ? nil : level.color)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Düngerpumpe \(stateText), letzte Stunde \(ml(dosing.dosedLastHourMl)), heute \(ml(dosing.dosedTodayMl))")
    }
}
