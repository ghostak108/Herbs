import Foundation
import Observation

/// Die Kräuter im Turm, nur auf diesem iPhone (C82). Eine Quelle für die Zeile in den Einstellungen und die Seite; Regeln: `HerbRules`.
@MainActor
@Observable
final class HerbStore {
    private(set) var herbs: [PlantedHerb]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        herbs = HerbRules.load(from: defaults)
    }

    func add(_ herb: Herb, planted: HerbDay) {
        herbs.append(PlantedHerb(kind: herb.rawValue, planted: planted))
        save()
    }

    /// Ersetzt den Eintrag mit derselben Kennung, die Reihenfolge bleibt.
    func update(_ herb: PlantedHerb) {
        guard let index = herbs.firstIndex(where: { $0.id == herb.id }), herbs[index] != herb else { return }
        herbs[index] = herb
        save()
    }

    func remove(_ id: PlantedHerb.ID) {
        herbs.removeAll { $0.id == id }
        save()
    }

    private func save() { HerbRules.save(herbs, to: defaults) }
}
