import Combine
import SwiftUI

/// Unterseite „Meine Kräuter“ (C82): was gerade im Turm wächst und seit wann. Bleibt auf diesem iPhone, das Gerät weiß davon nichts.
struct HerbsPage: View {
    @Environment(SettingsModel.self) private var model
    @Environment(HerbStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sheet: HerbSheet.Mode?
    @State private var today = HerbDay(.now)

    var body: some View {
        // `CardPage` statt `SettingsCards`: Hinweise zum Gerätestand haben mit dieser Liste nichts zu tun.
        CardPage(intro: SettingsPage.herbs.intro) {
            if store.herbs.isEmpty {
                emptyCard
            } else {
                RowCard(items: store.herbs) { herb in
                    Button { sheet = .edit(herb) } label: { HerbRow(herb: herb, today: today) }
                        .buttonStyle(.plain)
                }
                addButton.buttonStyle(PillButtonStyle(kind: .secondary))
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: store.herbs)
        .settingsPage(SettingsPage.herbs.title, model: model)
        .sheet(item: $sheet) { HerbSheet(mode: $0, today: today) }
        // Bleibt die Seite über Mitternacht offen, zählt sie weiter.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in today = HerbDay(.now) }
        .onAppear { today = HerbDay(.now) }
    }

    private var addButton: some View {
        Button("Kraut hinzufügen", systemImage: "plus") { sheet = .add }
    }

    private var emptyCard: some View {
        HerbsCard(ornament: false) {
            VStack(spacing: 12) {
                HerbDisc(herb: .basil, size: 150).padding(.top, 8)
                Text("Noch nichts eingepflanzt").font(.herbsHero).foregroundStyle(HydroColors.ink).accessibilityAddTraits(.isHeader)
                Text("Trag deine Kräuter ein, dann siehst du, wie lange sie schon wachsen.")
                    .foregroundStyle(HydroColors.inkSecondary)
                addButton.buttonStyle(PillButtonStyle()).padding(.top, 8)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct HerbRow: View {
    let herb: PlantedHerb
    let today: HerbDay

    var body: some View {
        HStack(spacing: 14) {
            HerbDisc(herb: herb.herb, size: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(herb.name).herbsCardTitleStyle().foregroundStyle(HydroColors.ink)
                Text(HerbRules.ageText(planted: herb.planted, today: today)).font(.subheadline).foregroundStyle(HydroColors.inkSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            CardChevron()
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Blatt zum Hinzufügen (Raster) und zum Ändern oder Entfernen (große Zeichnung).
struct HerbSheet: View {
    enum Mode: Identifiable {
        case add
        case edit(PlantedHerb)

        var id: String {
            switch self {
            case .add: "add"
            case .edit(let herb): herb.id.uuidString
            }
        }
    }

    let mode: Mode
    let today: HerbDay
    @Environment(HerbStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Startwerte aus `mode`, danach gehört der Entwurf dem Blatt.
    @State private var kind: String?
    @State private var date: Date

    init(mode: Mode, today: HerbDay) {
        self.mode = mode
        self.today = today
        switch mode {
        case .add:
            _kind = State(initialValue: nil)
            _date = State(initialValue: today.noon())
        case .edit(let herb):
            _kind = State(initialValue: herb.kind)
            // Ein Tag in der Zukunft (Uhr verstellt) läge außerhalb der Auswahl.
            _date = State(initialValue: min(herb.planted.noon(), today.noon()))
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    switch mode {
                    case .add: addContent
                    case .edit(let herb): editContent(herb)
                    }
                }
                .foregroundStyle(HydroColors.ink)
                .padding()
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            }
            .background(HerbsColors.paper)
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly)
                }
            }
        }
        .hapticOnChange(kind)
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 620)
        #endif
    }

    private var title: String {
        switch mode {
        case .add: "Kraut hinzufügen"
        case .edit(let herb): herb.name
        }
    }

    // MARK: Hinzufügen

    @ViewBuilder private var addContent: some View {
        // Bei den größten Schriften eine Spalte: „Pfefferminze“ bräche sonst mitten im Wort um.
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 12), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
            ForEach(Herb.allCases) { herb in
                HerbTile(herb: herb, selected: kind == herb.rawValue) { kind = herb.rawValue }
            }
        }
        HerbsCard(ornament: false) { dateRow.padding(.vertical, -6) }
        Button("Hinzufügen") {
            guard let herb = kind.flatMap(Herb.init) else { return }
            store.add(herb, planted: HerbDay(date))
            dismiss()
        }
        .buttonStyle(PillButtonStyle())
        .disabled(kind == nil)
    }

    // MARK: Ändern

    @ViewBuilder private func editContent(_ herb: PlantedHerb) -> some View {
        let changed = PlantedHerb(id: herb.id, kind: kind ?? herb.kind, planted: HerbDay(date))
        VStack(spacing: 12) {
            HerbDisc(herb: changed.herb, size: 170)
            Text(HerbRules.ageText(planted: changed.planted, today: today)).font(.herbsHero).multilineTextAlignment(.center)
        }
        .padding(.vertical, 8)
        HerbsCard(ornament: false) {
            VStack(spacing: 8) {
                AdaptiveStack {
                    Text("Kraut").frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
                    Picker("Kraut", selection: $kind) {
                        if herb.herb == nil { Text(herb.name).tag(Optional(herb.kind)) }
                        ForEach(Herb.allCases) { Text($0.name).tag(Optional($0.rawValue)) }
                    }
                    .labelsHidden()
                    .tint(HydroColors.ink)
                    .padding(.horizontal, -12)     // Innenabstand des Menüs: bündig mit Datum und Text
                }
                .frame(minHeight: 44)
                Divider()
                dateRow
            }
            .padding(.vertical, -6)
        }
        Button("Sichern") {
            store.update(changed)
            dismiss()
        }
        .buttonStyle(PillButtonStyle())
        .disabled(changed == herb)
        // Ohne Rückfrage (Noah, C82): zwei bewusste Tipps, und ein Kraut ist schnell wieder eingetragen.
        Button(role: .destructive) {
            store.remove(herb.id)
            dismiss()
        } label: {
            Text("Aus dem Turm nehmen").foregroundStyle(HydroColors.alert).multilineTextAlignment(.center)
        }
        .buttonStyle(PillButtonStyle(kind: .secondary))
    }

    private var dateRow: some View {
        AdaptiveStack {
            Text("Eingesetzt am").frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
            DatePicker("Eingesetzt am", selection: $date, in: ...today.noon(), displayedComponents: .date)
                .labelsHidden()
                .tint(HydroColors.brand)
        }
        .frame(minHeight: 44)
    }
}

private struct HerbTile: View {
    let herb: Herb
    let selected: Bool
    let choose: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 6))
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        Button(action: choose) {
            layout {
                HerbDrawing(herb: herb).frame(width: large ? 72 : 92, height: large ? 72 : 92)
                Text(herb.name).herbsCardTitleStyle().foregroundStyle(HydroColors.ink)
                    .frame(maxWidth: large ? .infinity : nil, alignment: .leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: large ? 96 : 146)
            .background(HydroColors.card, in: shape)
            // Rand und Haken liegen darüber: Beim Auswählen verschiebt sich nichts.
            .overlay(shape.strokeBorder(selected ? HydroColors.brand : HydroColors.edge, lineWidth: selected ? 2.5 : 1))
            // Bei den größten Schriften reicht der Name bis zum Rand, dort sitzt der Haken an der Zeichnung.
            .overlay(alignment: large ? .topLeading : .topTrailing) {
                Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(HydroColors.brand)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .padding(large ? 6 : 10).opacity(selected ? 1 : 0).accessibilityHidden(true)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(herb.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
