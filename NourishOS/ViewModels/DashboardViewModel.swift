import Foundation
import SwiftUI
import SwiftData
import UIKit

@MainActor
final class DashboardViewModel: ObservableObject {
    @Published var selectedImages: [UIImage] = []
    @Published var isAnalyzing = false
    @Published var detectedItems: [DetectedIngredient] = []
    @Published var shoppingGaps: [ShoppingGap] = []
    @Published var errorMessage: String?

    let weeklyDietPlan: [WeeklyPlanRequirement] = [
        .init(ingredient: "egg", requiredQuantity: 5, unit: "count"),
        .init(ingredient: "milk", requiredQuantity: 1, unit: "gallon"),
        .init(ingredient: "carrot", requiredQuantity: 6, unit: "count"),
        .init(ingredient: "spinach", requiredQuantity: 2, unit: "bag")
    ]

    private let visionService: VisionService
    private let modelContext: ModelContext

    init(modelContext: ModelContext, visionService: VisionService) {
        self.modelContext = modelContext
        self.visionService = visionService
    }

    func addImage(_ image: UIImage) {
        guard selectedImages.count < 3 else { return }
        withAnimation(.spring(duration: 0.35)) {
            selectedImages.append(image)
        }
    }

    func analyzeImages() async {
        guard !selectedImages.isEmpty else { return }
        isAnalyzing = true
        errorMessage = nil

        do {
            let items = try await visionService.analyzeFridgeImages(selectedImages)
            detectedItems = items
            persist(items)
            shoppingGaps = generateShoppingGaps(stock: items, requirements: weeklyDietPlan)
        } catch {
            errorMessage = error.localizedDescription
        }

        isAnalyzing = false
    }

    private func persist(_ items: [DetectedIngredient]) {
        for item in items {
            modelContext.insert(
                InventoryItem(
                    name: item.name,
                    quantity: item.quantity,
                    unit: item.unit,
                    category: item.category
                )
            )
        }

        do {
            try modelContext.save()
        } catch {
            errorMessage = "Could not save inventory locally."
        }
    }

    private func generateShoppingGaps(stock: [DetectedIngredient], requirements: [WeeklyPlanRequirement]) -> [ShoppingGap] {
        let stockMap = Dictionary(grouping: stock) { ($0.name.lowercased(), $0.unit.lowercased()) }
            .mapValues { $0.reduce(0) { $0 + $1.quantity } }

        return requirements.compactMap { need in
            let key = (need.ingredient.lowercased(), need.unit.lowercased())
            let available = stockMap[key, default: 0]
            let missing = need.requiredQuantity - available
            guard missing > 0 else { return nil }
            return ShoppingGap(ingredient: need.ingredient, missingQuantity: missing, unit: need.unit)
        }
    }
}
