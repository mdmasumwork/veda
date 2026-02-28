import Foundation
import SwiftData

@Model
final class InventoryItem {
    var name: String
    var quantity: Double
    var unit: String
    var category: String
    var updatedAt: Date

    init(name: String, quantity: Double, unit: String, category: String, updatedAt: Date = .now) {
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.category = category
        self.updatedAt = updatedAt
    }
}

struct WeeklyPlanRequirement: Identifiable, Hashable {
    let id = UUID()
    let ingredient: String
    let requiredQuantity: Double
    let unit: String
}

struct ShoppingGap: Identifiable, Hashable {
    let id = UUID()
    let ingredient: String
    let missingQuantity: Double
    let unit: String
}
