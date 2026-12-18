import SwiftUI

/// pH-Skala für die Karte „Säuregrad“: Leiste von „sauer“ bis „basisch“, grüner Bereich, runder Marker.
/// Der Marker gleitet bei neuem Messwert an seine Stelle (mit „Bewegung reduzieren“ springt er). Der Zustand
/// steht zusätzlich als Abzeichen (Symbol + Wort) in der Karte; die Skala trägt ihn nie allein.
struct PhScale: View {
    let gauge: PhGauge
    let level: HomeLevel
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Leiste und Marker wachsen nur bis zur Stufe „xxxLarge“ mit: bei der größten Schrift würde der Marker sonst die Leiste verdecken.
            PhTrack(gauge: gauge, level: level).dynamicTypeSize(...DynamicTypeSize.xxxLarge)

            HStack {
                Text("sauer")
                Spacer(minLength: 12)
                Text("basisch")
            }
            .font(.hydroLabel)
            .foregroundStyle(HydroColors.inkSecondary)

            Text(caption).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Säuregrad-Skala")
        .accessibilityValue(caption)
    }
}

private struct PhTrack: View {
    let gauge: PhGauge
    let level: HomeLevel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var trackHeight: CGFloat = 12
    @ScaledMetric(relativeTo: .body) private var markerSize: CGFloat = 26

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
                    Capsule().fill(HydroColors.green.opacity(0.55))
                        .frame(width: max(hi - lo, 6), height: trackHeight)
                        .offset(x: lo + markerSize / 2)
                }
                Circle()
                    .fill(markerColor)
                    .overlay(Circle().stroke(HydroColors.card, lineWidth: 3))
                    .frame(width: markerSize, height: markerSize)
                    .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                    .offset(x: gauge.position * usable)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.8), value: gauge.position)
            }
            .frame(height: markerSize)
        }
        .frame(height: markerSize)
    }

    private var markerColor: Color {
        switch level {
        case .good: HydroColors.green
        case .notice: HydroColors.sun
        case .action: HydroColors.alert
        case .unknown: HydroColors.inkSecondary
        }
    }
}
