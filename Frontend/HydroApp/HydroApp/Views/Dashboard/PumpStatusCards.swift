import SwiftUI

/// Status der Tauchpumpe (nur EIN/AUS, API.md Abschnitt 6).
struct CirculationCard: View {
    let circulation: Circulation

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
        case .off: "dauerhaft aus"
        case .failsafe: "Sicherheitsmodus"
        case .unknown: "unbekannter Modus"
        }
    }

    private var reasonText: String {
        switch circulation.reason {
        case .schedule: "laut Zeitplan"
        case .manual: "manuell geschaltet"
        case .failsafe: "WLAN oder Uhrzeit fehlt, Pumpe läuft sicherheitshalber"
        case .dryRunProtection: "Trockenlaufschutz: Füllstand zu niedrig"
        case .unknown: "Grund unbekannt"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Tauchpumpe", systemImage: "arrow.triangle.2.circlepath")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Image(systemName: circulation.on ? "power.circle.fill" : "power.circle")
                    .foregroundStyle(circulation.on ? Color.green : Color.secondary)
                Text(circulation.on ? "An" : "Aus")
                    .font(.system(.title2, design: .rounded, weight: .semibold))
            }
            Text("Modus: \(modeText)").font(.caption)
            Text(reasonText)
                .font(.caption)
                .foregroundStyle(level == .normal ? Color.secondary : level.color)
            Text(circulation.sinceUtc.isDeviceTimeSet ? "seit \(circulation.sinceUtc.formatted(date: .omitted, time: .shortened))" : "Beginn unbekannt")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .cardBackground(tint: level == .normal ? nil : level.color)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Tauchpumpe \(circulation.on ? "an" : "aus"), Modus \(modeText), \(reasonText)")
    }
}

/// Status der Dosierpumpe (Stepper) mit Stundenmenge gegen die Grenze aus den Einstellungen.
struct DosingCard: View {
    let dosing: Dosing
    var maxPerHourMl: Double?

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
            Label("Dosierpumpe", systemImage: "eyedropper.halffull")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Image(systemName: stateSymbol)
                    .foregroundStyle(dosing.state == .running ? Color.green : (dosing.state == .blocked ? Color.orange : Color.secondary))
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
            Text("Heute: \(ml(dosing.dosedTodayMl))").font(.caption).foregroundStyle(.secondary)
            if dosing.state == .blocked {
                Label("Stundengrenze erreicht", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
            if !dosing.calibrated {
                Label("nicht kalibriert", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .cardBackground(tint: level == .normal ? nil : level.color)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Dosierpumpe \(stateText), letzte Stunde \(ml(dosing.dosedLastHourMl)), heute \(ml(dosing.dosedTodayMl))")
    }
}
