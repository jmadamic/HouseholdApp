// ReadyPlant.swift
// Something growing, indoors or out, that's ready to pick or has a harvest
// coming. Drives the shopping list's "Growing" hint and the Ready Soon list.

import Foundation

struct ReadyPlant: Identifiable {
    let id: String
    let name: String
    /// "2 zucchinis ready in 3 days", "Ready whenever"
    let label: String
    let quantity: String?
    let isAlwaysReady: Bool
    /// 0 or less = ready now.
    let daysUntilReady: Int

    var isReadyNow: Bool { daysUntilReady <= 0 }

    init?(_ plant: GardenPlantDoc) {
        guard !plant.isFullyHarvested else { return nil }
        self.init(id: plant.id, name: plant.name, quantity: plant.quantity,
                  alwaysReady: plant.alwaysReady, next: plant.nextHarvest)
    }

    init?(_ plant: HousePlantDoc) {
        self.init(id: plant.id, name: plant.name, quantity: nil,
                  alwaysReady: plant.alwaysReady, next: plant.nextHarvest)
    }

    private init?(id: String, name: String, quantity: String?, alwaysReady: Bool, next: PlantHarvest?) {
        guard alwaysReady || next != nil else { return nil }
        self.id = id
        self.name = name
        self.quantity = quantity
        isAlwaysReady = alwaysReady
        label = alwaysReady ? "Ready whenever" : next?.readyLabel ?? ""
        daysUntilReady = alwaysReady ? 0 : next?.daysUntilReady ?? 0
    }

    /// Ready now or within `days`: ready-whenever plants first, then soonest.
    static func soon(outdoor: [GardenPlantDoc], indoor: [HousePlantDoc], withinDays days: Int = 14) -> [ReadyPlant] {
        (outdoor.compactMap(ReadyPlant.init) + indoor.compactMap(ReadyPlant.init))
            .filter { $0.daysUntilReady <= days }
            .sorted { ($0.isAlwaysReady ? 0 : 1, $0.daysUntilReady) < ($1.isAlwaysReady ? 0 : 1, $1.daysUntilReady) }
    }

    /// The plant to mention on a shopping item: ready within a week, and its
    /// name matches.
    static func match(_ itemName: String, outdoor: [GardenPlantDoc], indoor: [HousePlantDoc]) -> ReadyPlant? {
        soon(outdoor: outdoor, indoor: indoor, withinDays: 7).first { $0.matches(itemName) }
    }

    /// Ignores case, either way round ("Zucchini" ↔ "2 zucchinis").
    private func matches(_ itemName: String) -> Bool {
        let plant = name.trimmingCharacters(in: .whitespaces).lowercased()
        let item  = itemName.trimmingCharacters(in: .whitespaces).lowercased()
        guard !plant.isEmpty, !item.isEmpty else { return false }
        return item.contains(plant) || plant.contains(item)
    }
}
