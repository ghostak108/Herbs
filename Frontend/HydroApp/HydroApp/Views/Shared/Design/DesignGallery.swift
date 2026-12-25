import SwiftUI

/// Vorschau aller Bausteine (nur im Entwicklermodus über die Einstellungen erreichbar). Dient der
/// Sichtprüfung von hell/dunkel und größter Schrift.
struct DesignGallery: View {
    @ScaledMetric(relativeTo: .caption) private var swatchWidth = 90.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SectionHeader("Meine Pflanzen", subtitle: "Hier siehst du, wie es deinen Pflanzen geht.", systemImage: "leaf.fill")
                HerbsCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Wasser").font(.hydroHeadline).foregroundStyle(HydroColors.ink)
                        Text("Es ist genug Wasser im Behälter.").font(.hydroBody).foregroundStyle(HydroColors.inkSecondary)
                        StatusBadge(.good, "Genug")
                    }
                }
                HerbsCard {
                    VStack(alignment: .leading, spacing: 10) {
                        StatusBadge(.notice, "Bald nachsehen")
                        StatusBadge(.warning, "Jetzt handeln")
                        StatusBadge(.neutral, "Kein Wert")
                    }
                }
                Button("Weiter gießen", systemImage: "play.fill") {}.buttonStyle(PillButtonStyle())
                Button("Werte ansehen") {}.buttonStyle(PillButtonStyle(kind: .secondary))
                Button("Düngen") {}.buttonStyle(PillButtonStyle(kind: .soft))
                Button("Lauf abbrechen", systemImage: "stop.fill") {}.buttonStyle(PillButtonStyle(kind: .alert))
                swatches([("Marke", HydroColors.brand), ("Gut", HydroColors.green), ("Wasser", HydroColors.water), ("Erde", HydroColors.earth),
                          ("Sonne", HydroColors.sun), ("Alarm", HydroColors.alert)])
                herbsPreview
            }
            .padding()
        }
        .background(HydroColors.background.ignoresSafeArea())
        .navigationTitle("Designvorschau")
    }

    /// Markenbausteine auf dem Herbs-Hintergrund (Logo, Wortmarke, Button, Ornamente) und die Herbs-Farben.
    private var herbsPreview: some View {
        VStack(spacing: 12) {
            VStack(spacing: 20) {
                HerbsLogo(size: 64)
                HerbsWordmark(tagline: WelcomeRules.tagline)
                Text("Willkommen bei Herbs").font(.herbsTitle).foregroundStyle(HerbsColors.cream)
                Button("Einrichten") {}.buttonStyle(PillButtonStyle(kind: .cream))
            }
            .padding(24).padding(.bottom, 80)
            .frame(maxWidth: .infinity)
            .background(HerbsBackground().clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)))
            swatches([("Grün", HerbsColors.green), ("Tief", HerbsColors.greenDeep), ("Creme", HerbsColors.cream),
                      ("Tinte", HerbsColors.creamInk), ("Papier", HerbsColors.paper)])
        }
    }

    /// Farbfelder mit Namen; brechen bei großer Schrift in Zeilen um statt Wörter zu zerreißen.
    private func swatches(_ items: [(String, Color)]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: swatchWidth), spacing: 12)], spacing: 12) {
            ForEach(items, id: \.0) { name, color in
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 8).fill(color).frame(height: 36)
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(HydroColors.inkSecondary.opacity(0.4)))
                    Text(name).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                }
            }
        }
    }
}

#Preview { NavigationStack { DesignGallery() } }
