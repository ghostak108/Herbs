import SwiftUI

/// Aktive Alarme des Geräts, schwerste zuerst. Unbekannte Codes erscheinen als generische Warnung.
struct AlarmSection: View {
    let alarms: [Alarm]

    private var sorted: [Alarm] {
        alarms.sorted { (rank($0.severity), $1.sinceUtc) > (rank($1.severity), $0.sinceUtc) }
    }

    private func rank(_ severity: Severity) -> Int {
        switch severity {
        case .critical: 2
        case .warning, .unknown: 1
        case .info: 0
        }
    }

    private func tint(_ severity: Severity) -> Color {
        switch severity {
        case .critical: HydroColors.alert
        case .warning, .unknown: HydroColors.sunText
        case .info: HydroColors.water
        }
    }

    private func symbol(_ severity: Severity) -> String {
        switch severity {
        case .critical: "exclamationmark.octagon.fill"
        case .warning, .unknown: "exclamationmark.triangle.fill"
        case .info: "info.circle.fill"
        }
    }

    private func detail(_ alarm: Alarm) -> String {
        var parts: [String] = []
        if let metric = AlarmText.metric(of: alarm.code), let value = alarm.value {
            var text = "Wert \(MetricFormat.withUnit(value, for: metric))"
            if let limit = alarm.limit { text += ", Grenze \(MetricFormat.withUnit(limit, for: metric))" }
            parts.append(text)
        }
        parts.append(alarm.sinceUtc.isDeviceTimeSet ? "seit \(alarm.sinceUtc.formatted(date: .omitted, time: .shortened))" : "Beginn unbekannt")
        return parts.joined(separator: " · ")
    }

    var body: some View {
        if !alarms.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(sorted) { alarm in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: symbol(alarm.severity)).foregroundStyle(tint(alarm.severity))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(AlarmText.title(for: alarm.code)).font(.subheadline.weight(.semibold))
                            Text(detail(alarm)).font(.caption).foregroundStyle(HydroColors.inkSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .cardBackground(tint: sorted.contains { $0.severity == .critical } ? HydroColors.alert : HydroColors.sunText)
        }
    }
}
