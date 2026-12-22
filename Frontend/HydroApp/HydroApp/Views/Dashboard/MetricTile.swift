import SwiftUI

/// Darstellung des Füllstands. Offen laut API.md Abschnitt 11: analog (Prozent) oder nur Schaltsensor.
enum LevelDisplayMode: String, CaseIterable, Identifiable {
    case percent, switchOnly

    var id: Self { self }

    var title: String {
        switch self {
        case .percent: "Prozent"
        case .switchOnly: "OK / Niedrig"
        }
    }
}

extension TileLevel {
    var color: Color {
        switch self {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        case .unavailable: .gray
        }
    }

    /// Symbol zusätzlich zur Farbe (Farbe allein ist kein verlässliches Signal).
    var symbol: String {
        switch self {
        case .normal: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .critical: "exclamationmark.octagon.fill"
        case .unavailable: "slash.circle"
        }
    }

    var accessibilityName: String {
        switch self {
        case .normal: "in Ordnung"
        case .warning: "Warnung"
        case .critical: "kritisch"
        case .unavailable: "nicht verfügbar"
        }
    }
}

extension Metric {
    var symbol: String {
        switch self {
        case .airTempC: "thermometer.medium"
        case .airHumidityPct: "humidity"
        case .lux: "sun.max"
        case .waterTempC: "drop.fill"
        case .ecMsCm: "bolt.fill"
        case .ph: "testtube.2"
        case .levelPct, .waterLevelPct: "water.waves"
        case .airPressureHpa: "gauge.medium"
        }
    }
}

/// Gemeinsamer Kartenrahmen: dezente Füllung, bei Warnung farbiger Rand.
struct CardBackground: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var tint: Color?

    func body(content: Content) -> some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(HydroColors.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .background((tint ?? .clear).opacity(0.14), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                if let tint {
                    RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(tint.opacity(0.6), lineWidth: 1.5)
                }
            }
            .shadow(color: scheme == .light ? .black.opacity(0.08) : .clear, radius: 10, y: 3)
    }
}

extension View {
    func cardBackground(tint: Color? = nil) -> some View { modifier(CardBackground(tint: tint)) }
}

/// Eine Live-Kachel: Messgröße, Wert mit Einheit und Zustand (Farbe + Symbol + Text).
struct MetricTile: View {
    let metric: Metric
    let value: Double?
    let assessment: TileAssessment
    var levelMode: LevelDisplayMode = .percent
    var threshold: Threshold?

    private var isSwitchLevel: Bool { metric == .levelPct && levelMode == .switchOnly }

    /// Alte Werte: neutral statt grün. Warnungen behalten ihre Farbe.
    private var color: Color { assessment.level == .normal && !assessment.looksGood ? .gray : assessment.level.color }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(metric.title, systemImage: metric.symbol)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            valueView

            if metric == .levelPct, levelMode == .percent, assessment.showsValue, let value {
                ProgressView(value: min(max(value, 0), 100), total: 100)
                    .tint(color)
            }

            Label {
                Text(assessment.note)
            } icon: {
                Image(systemName: assessment.level == .normal && !assessment.looksGood ? "clock" : assessment.level.symbol).foregroundStyle(color)
            }
                .font(.caption)
                .foregroundStyle(assessment.level == .normal ? Color.secondary : assessment.level.color)
                .lineLimit(2)
        }
        .cardBackground(tint: assessment.level == .normal ? nil : assessment.level.color)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(metric.title), \(spokenValue), \(assessment.isCurrent ? "" : "zuletzt ")\(assessment.level.accessibilityName)")
    }

    @ViewBuilder
    private var valueView: some View {
        if assessment.showsValue, let value {
            if isSwitchLevel {
                Text(switchText(value))
                    .font(.system(.title, design: .rounded, weight: .semibold))
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(MetricFormat.number(value, for: metric))
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    if !metric.unit.isEmpty {
                        Text(metric.unit).font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
        } else {
            Text("–")
                .font(.system(.title, design: .rounded, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }

    private var spokenValue: String {
        guard assessment.showsValue, let value else { return assessment.detail ?? "kein Wert" }
        if isSwitchLevel { return switchText(value) }
        return MetricFormat.withUnit(value, for: metric)
    }

    /// Text der Füllstand-Kachel im Schalter-Modus: „Leer“ (kritisch), „Niedrig“ oder „OK“.
    private func switchText(_ value: Double) -> String {
        if assessment.level == .critical { return "Leer" }
        return TileAssessor.levelIsLow(value: value, threshold: threshold) ? "Niedrig" : "OK"
    }
}
