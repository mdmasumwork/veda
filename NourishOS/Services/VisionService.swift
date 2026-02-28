import Foundation
import UIKit

struct VisionService {
    enum VisionError: LocalizedError {
        case noImages
        case tooManyImages
        case invalidImageData
        case badResponse

        var errorDescription: String? {
            switch self {
            case .noImages:
                return "Please provide at least one photo."
            case .tooManyImages:
                return "You can upload a maximum of 3 photos per analysis."
            case .invalidImageData:
                return "One or more images could not be encoded for upload."
            case .badResponse:
                return "The AI response could not be parsed."
            }
        }
    }

    private let apiKey: String
    private let model: String
    private let session: URLSession

    init(apiKey: String, model: String = "gpt-4o-mini", session: URLSession = .shared) {
        self.apiKey = apiKey
        self.model = model
        self.session = session
    }

    func analyzeFridgeImages(_ images: [UIImage]) async throws -> [DetectedIngredient] {
        guard !images.isEmpty else { throw VisionError.noImages }
        guard images.count <= 3 else { throw VisionError.tooManyImages }

        let payload = try makePayload(for: images)
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw VisionError.badResponse
        }

        let decoded = try JSONDecoder().decode(OpenAIResponse.self, from: data)
        guard let text = decoded.outputText else { throw VisionError.badResponse }
        let ingredientData = Data(text.utf8)
        let ingredients = try JSONDecoder().decode([DetectedIngredient].self, from: ingredientData)
        return mergeDuplicateIngredients(ingredients)
    }

    private func makePayload(for images: [UIImage]) throws -> OpenAIRequest {
        let instructions = """
        You are a fridge inventory analyzer.
        Analyze all provided fridge images together and return JSON only.
        Required schema:
        [
          {"name":"eggs","quantity":3,"unit":"count","category":"protein"}
        ]
        Rules:
        1) Merge duplicates from multiple angles/photos.
        2) Normalize item names to singular lowercase.
        3) Estimate quantity when exact values are unclear.
        4) Use category values from: produce, dairy, protein, grains, condiments, beverages, frozen, other.
        """

        let imageParts: [OpenAIRequest.Input.Content] = try images.map { image in
            guard let data = image.jpegData(compressionQuality: 0.8) else {
                throw VisionError.invalidImageData
            }
            let base64 = data.base64EncodedString()
            return .init(type: "input_image", text: nil, imageURL: "data:image/jpeg;base64,\(base64)")
        }

        var content: [OpenAIRequest.Input.Content] = [
            .init(type: "input_text", text: instructions, imageURL: nil)
        ]
        content.append(contentsOf: imageParts)

        return OpenAIRequest(
            model: model,
            input: [.init(role: "user", content: content)],
            text: .init(format: .init(type: "json"))
        )
    }

    private func mergeDuplicateIngredients(_ items: [DetectedIngredient]) -> [DetectedIngredient] {
        let grouped = Dictionary(grouping: items) { ($0.name.lowercased(), $0.unit.lowercased()) }
        return grouped.map { key, values in
            let quantity = values.reduce(0) { $0 + $1.quantity }
            return DetectedIngredient(name: key.0, quantity: quantity, unit: key.1, category: values.first?.category ?? "other")
        }
        .sorted { $0.name < $1.name }
    }
}

struct DetectedIngredient: Codable, Hashable, Identifiable {
    var id: String { "\(name)-\(unit)" }
    let name: String
    let quantity: Double
    let unit: String
    let category: String
}

private struct OpenAIRequest: Encodable {
    let model: String
    let input: [Input]
    let text: TextConfig

    struct Input: Encodable {
        let role: String
        let content: [Content]

        struct Content: Encodable {
            let type: String
            let text: String?
            let imageURL: String?

            enum CodingKeys: String, CodingKey {
                case type
                case text
                case imageURL = "image_url"
            }
        }
    }

    struct TextConfig: Encodable {
        let format: Format

        struct Format: Encodable {
            let type: String
        }
    }
}

private struct OpenAIResponse: Decodable {
    let output: [OutputItem]

    var outputText: String? {
        output
            .flatMap(\.content)
            .first(where: { $0.type == "output_text" })?
            .text
    }

    struct OutputItem: Decodable {
        let content: [OutputContent]
    }

    struct OutputContent: Decodable {
        let type: String
        let text: String?
    }
}
