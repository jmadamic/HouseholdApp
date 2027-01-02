// PlantStores.swift
// Both plant stores behind one set of actions, so a view doesn't need to know
// which collection a plant is in.

import Foundation

@MainActor
struct PlantStores {
    let indoor: HousePlantStore     // also holds the care jobs for both kinds
    let outdoor: GardenStore
    let householdId: String

    func plant(_ id: String) -> (any PlantDoc)? {
        indoor.plant(id) ?? outdoor.plants.first { $0.id == id }
    }

    func plants(on side: PlantSide) -> [any PlantDoc] {
        side == .indoor ? indoor.plants : outdoor.plants
    }

    /// Rooms or spots in use on a side, for suggestions.
    func rooms(on side: PlantSide) -> [String] {
        Set(plants(on: side).compactMap(\.room)).sorted()
    }

    func save(_ plant: any PlantDoc) {
        if let plant = plant as? HousePlantDoc { indoor.save(plant, householdId: householdId) }
        if let plant = plant as? GardenPlantDoc { outdoor.save(plant, householdId: householdId) }
    }

    /// Only the photo list, so an edit made on another phone meanwhile stays.
    func setPhotos(_ photos: [PlantPhoto], of plantId: String) {
        switch plant(plantId)?.side {
        case .indoor:  indoor.setPhotos(photos, plantId: plantId, householdId: householdId)
        case .outdoor: outdoor.setPhotos(photos, plantId: plantId, householdId: householdId)
        case nil:      break
        }
    }

    /// Checks one harvest off, or back on.
    func toggleHarvest(_ harvestId: String, of plantId: String) {
        guard var plant = plant(plantId) else { return }
        var all = plant.allHarvests
        guard let index = all.firstIndex(where: { $0.id == harvestId }) else { return }
        all[index].isHarvested.toggle()
        all[index].harvestedAt = all[index].isHarvested ? Date() : nil
        if plant.side == .indoor {
            indoor.setHarvests(all, plantId: plantId, householdId: householdId)
        } else {
            plant.harvests = all
            save(plant)   // also rewrites the fields older builds read
        }
    }

    /// Deletes a plant and its care, with Undo. Photos go once Undo can't
    /// bring the plant back.
    func delete(_ plant: any PlantDoc, undoCenter: UndoCenter) {
        let care = indoor.care(for: plant.id)
        if let plant = plant as? HousePlantDoc {
            indoor.delete(plant, householdId: householdId, keepPhotos: true)
        } else if let plant = plant as? GardenPlantDoc {
            indoor.deleteCare(for: plant.id, householdId: householdId)
            outdoor.delete(plant, householdId: householdId, keepPhotos: true)
        }
        undoCenter.show("Deleted \"\(plant.name)\"", undo: {
            save(plant)
            for job in care { indoor.save(job, householdId: householdId) }
        }, expire: {
            PhotoStore.delete(ids: plant.plantPhotos.map(\.id), householdId: householdId)
        })
    }
}
