#if DEBUG
import SwiftUI

/// Nur in Debug-Builds: löst Fehlerzustände des `MockDeviceClient` aus, um das Dashboard zu prüfen.
/// Ein Blatt statt eines Menüs: Das Menü war länger als der Bildschirm, und Untermenüs öffneten sich bei laufenden Messwerten nicht.
/// Greift per Typprüfung auf den Mock zu; mit dem echten Gerät (Phase 7) erscheint das Menü nicht.
struct DebugFaultMenu: View {
    @Environment(AppState.self) private var app
    @State private var isOpen = false
    @State private var active: Set<MockFault> = []
    @State private var tightWaterLimit = false
    @State private var noClimate = false
    @State private var noLux = false
    @State private var forcedBlock: AutoDosingBlockReason?

    private let deviceFaults: [(String, MockFault)] = [
        ("Tank leer", .tankEmpty),
        ("Dosierlimit erreicht", .dosingLimitReached),
        ("Einstellungen: rev_conflict (einmalig)", .revConflict),
        ("Live-Kanal getrennt", .liveDisconnected),
        ("REST-Timeout", .timeout),
        ("Notprogramm (Uhrzeit fehlt)", .criticalAlarm),
        ("WLAN über 10 min weg", .wifiLost),
    ]

    private let sensorFaults: [(String, MockFault)] = [
        ("Sensorfehler Wassertemp.", .sensorError(.waterTempC)),
        ("Sensorfehler Füllstand", .sensorError(.levelPct)),
        ("Sensorfehler EC", .sensorError(.ecMsCm)),
        ("Sensorfehler Lufttemp.", .sensorError(.airTempC)),
        ("EC-Wert veraltet", .staleSensor(.ecMsCm)),
        ("pH außerhalb der Grenzen", .phOutOfRange),
        ("EC-Sonde ab (Wert nahe 0)", .ecNearZero),
        ("EC über Messbereich", .ecOverRange),
    ]

    var body: some View {
        if let mock = app.client as? MockDeviceClient {
            Button("Mock-Fehler", systemImage: "ladybug") { isOpen = true }
                .sheet(isPresented: $isOpen) {
                    NavigationStack {
                        Form { entries(mock) }
                            .navigationTitle("Mock-Fehler")
                            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { isOpen = false } } }
                    }
                    #if os(macOS)
                    .frame(minWidth: 420, minHeight: 520)
                    #endif
                }
        }
    }

    @ViewBuilder
    private func entries(_ mock: MockDeviceClient) -> some View {
        Button("Sperrgründe durchlaufen (je 5 s)") {
            Task {
                for reason in AutoDosingBlockReason.allCases where reason != .unknown {
                    forcedBlock = reason
                    await mock.setFault(.forcedBlock(reason), enabled: true)
                    try? await Task.sleep(for: .seconds(5))
                    await mock.setFault(.forcedBlock(reason), enabled: false)
                }
                forcedBlock = nil
            }
        }
        Toggle("Klimasensor nicht verbaut", isOn: Binding(
            get: { noClimate },
            set: { on in noClimate = on; Task { await mock.setClimateSensorInstalled(!on) } }))
        Toggle("Lichtsensor nicht verbaut", isOn: Binding(
            get: { noLux },
            set: { on in noLux = on; Task { await mock.setLuxInstalled(!on) } }))
        Section("Sensoren") { toggles(sensorFaults, mock) }
        Section("Gerät und Verbindung") { toggles(deviceFaults, mock) }
        Picker("Düngesperre erzwingen", selection: Binding(
            get: { forcedBlock },
            set: { new in
                let old = forcedBlock
                forcedBlock = new
                Task {
                    if let old { await mock.setFault(.forcedBlock(old), enabled: false) }
                    if let new { await mock.setFault(.forcedBlock(new), enabled: true) }
                }
            })) {
            Text("keine").tag(AutoDosingBlockReason?.none)
            ForEach(AutoDosingBlockReason.allCases.filter { $0 != .unknown }, id: \.self) { reason in
                Text(reason.rawValue).tag(AutoDosingBlockReason?.some(reason))
            }
        }
        Toggle("Grenze Wassertemp. < Istwert", isOn: Binding(
            get: { tightWaterLimit },
            set: { on in
                tightWaterLimit = on
                Task { await setWaterLimit(on ? 20 : 26, mock: mock) }
            }))
        Button("Alle zurücksetzen", role: .destructive) {
            active.removeAll()
            forcedBlock = nil
            Task { await mock.clearFaults() }
            if tightWaterLimit {
                tightWaterLimit = false
                Task { await setWaterLimit(26, mock: mock) }
            }
        }
    }

    private func toggles(_ faults: [(String, MockFault)], _ mock: MockDeviceClient) -> some View {
        ForEach(faults, id: \.0) { title, fault in
            Toggle(title, isOn: Binding(
                get: { active.contains(fault) },
                set: { on in
                    if on { active.insert(fault) } else { active.remove(fault) }
                    Task { await mock.setFault(fault, enabled: on) }
                }))
        }
    }

    /// Ändert `thresholds.water_temp_C.max` im Mock (Merge-Patch) und lädt die Einstellungen neu.
    private func setWaterLimit(_ max: Double, mock: MockDeviceClient) async {
        guard let rev = app.settings?.settingsRev else { return }
        var patch = SettingsPatch(settingsRev: rev)
        patch.setThreshold(.waterTempC, max: .set(max))
        _ = try? await mock.updateSettings(patch)
        await app.reloadSettings()
    }
}
#endif
