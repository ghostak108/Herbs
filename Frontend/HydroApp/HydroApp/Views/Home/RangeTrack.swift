import SwiftUI

/// Leiste mit gutem Bereich und Marker. Nur Bild: Wert und Zustandswort stehen immer daneben.
struct RangeTrack: View {
    let gauge: RangeGauge
    let level: HomeLevel
    /// Schmal für die Übersicht, breit für die pH-Skala.
    var slim = false

    var body: some View { Track(gauge: gauge, level: level, scale: slim ? 0.55 : 1).dynamicTypeSize(...DynamicTypeSize.xxxLarge) }     // Ausnahme 200 %: nur Bild
}

private struct Track: View {
    let gauge: RangeGauge
    let level: HomeLevel
    let scale: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Auf Start liegen die Werte unter der Bühne: Dort rückt der Marker ohne Animation, sonst zeichnet sich Unsichtbares laufend neu.
    @Environment(\.decorResting) private var resting
    @ScaledMetric(relativeTo: .body) private var fullTrack: CGFloat = 12
    @ScaledMetric(relativeTo: .body) private var fullMarker: CGFloat = 26
    private var trackHeight: CGFloat { fullTrack * scale }
    private var markerSize: CGFloat { fullMarker * scale }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let usable = max(width - markerSize, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(HydroColors.inkSecondary.opacity(0.22)).frame(height: trackHeight)
                if gauge.hasBand {
                    let lo = (gauge.bandLo ?? 0) * usable
                    let hi = (gauge.bandHi ?? 1) * usable
                    // Der Marker-Mittelpunkt läuft von `markerSize/2` bis `width - markerSize/2`; das Band liegt darauf.
                    // Ein alter Stand zeigt nirgends Grün, wie bei den Ringen.
                    Capsule().fill((level == .unknown ? HydroColors.inkSecondary : HydroColors.green).opacity(0.55))
                        .frame(width: max(hi - lo, 6), height: trackHeight)
                        .offset(x: lo + markerSize / 2)
                }
                Circle()
                    .fill(markerColor)
                    .overlay(Circle().stroke(HydroColors.card, lineWidth: 3 * scale))
                    .frame(width: markerSize, height: markerSize)
                    .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                    .offset(x: gauge.position * usable)
                    .animation(reduceMotion || resting ? nil : .smooth(duration: 0.8), value: gauge.position)
            }
            .frame(height: markerSize)
        }
        .frame(height: markerSize)
    }

    private var markerColor: Color {
        switch level {
        case .good: HydroColors.green
        case .notice: HydroColors.sunText
        case .action: HydroColors.alert
        case .unknown, .settling: HydroColors.inkSecondary
        }
    }
}
