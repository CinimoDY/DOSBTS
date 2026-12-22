//
//  EditableFoodItem.swift
//  DOSBTS
//

import Foundation

// MARK: - ItemSource

/// Where a staged plate item's current name/carbs came from. Provenance only —
/// it never changes the carb math. DMNC-1561.
enum ItemSource: String, Equatable {
    case ai
    case barcode
    case history
    case manual
}

// MARK: - EditableFoodItem

/// Staging plate item — editable copy of a NutritionItem
struct EditableFoodItem: Identifiable, Equatable {
    var id = UUID()
    var name: String
    var carbsG: Double
    var isExpanded: Bool = false
    var baseServingG: Double? = nil  // From OFF serving_quantity, for portion presets
    var currentAmountG: Double? = nil // User-visible portion in g/ml (nil = amount field hidden)
    var carbsPerG: Double? = nil      // Carbs-per-gram ratio (nil = user overrode carbs directly)
    /// Index of the `NutritionItem` this row was staged from in the plate's
    /// `foodAnalysisResult.items`; nil for rows the user added. Corrections are
    /// attributed through this, never through the row's current position — a
    /// mid-list delete shifts positions but not identity (DMNC-1561).
    var originalIndex: Int? = nil
    var source: ItemSource = .manual
    /// What the food contains besides carbs, for the portion it was staged with.
    var nutrients: FoodNutrients? = nil
    /// The carbs of that portion.
    var nutrientsCarbsG: Double? = nil
}

// MARK: - Factories

extension EditableFoodItem {
    /// The one way a sourced row is built (DMNC-1561): a known serving sets the
    /// amount field and the carbs-per-gram link; no serving leaves both off.
    static func make(name: String, carbsG: Double, servingG: Double?, originalIndex: Int?, source: ItemSource, nutrients: FoodNutrients? = nil) -> EditableFoodItem {
        let serving = servingG.flatMap { $0 > 0 ? $0 : nil }
        return EditableFoodItem(
            name: name,
            carbsG: carbsG,
            baseServingG: serving,
            currentAmountG: serving,
            carbsPerG: serving.map { carbsG / $0 },
            originalIndex: originalIndex,
            source: source,
            nutrients: nutrients,
            nutrientsCarbsG: nutrients == nil ? nil : carbsG
        )
    }

    /// Numeric grams/ml from a serving string like "per 100g", "1 serving (30g)", "15 g".
    static func servingGrams(from servingSize: String?) -> Double? {
        guard let s = servingSize else { return nil }
        // The unit must end there: "1 glass" is not 1 g.
        let pattern = #"(\d+(?:[.,]\d+)?)\s*(?:gramm|grams?|gr|g|ml)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let range = Range(match.range(at: 1), in: s),
              let value = Double(servingNumber(s[range])),
              value > 0, value <= 2000 else { return nil }
        return value
    }

    /// "37,5" is a decimal comma, "1,000" a thousands one.
    private static func servingNumber(_ text: Substring) -> String {
        let parts = text.split(separator: ",")
        guard parts.count == 2 else { return String(text) }
        return parts[1].count == 3 && parts[0] != "0" ? parts.joined() : parts.joined(separator: ".")
    }
}

// MARK: - Item-scoped AI answer → one row

extension NutritionEstimate {
    /// What an item-scoped ASK AI answer writes into its row (DMNC-1561). One
    /// item: that item, with its serving. Several ("popcorn with butter" →
    /// popcorn + butter): the summed carbs under the estimate's description,
    /// with no serving — a per-gram link across mixed items would be fiction.
    /// nil when the AI identified nothing.
    var singleRowReplacement: (name: String, carbsG: Double, servingG: Double?, nutrients: FoodNutrients?)? {
        switch items.count {
        case 0:
            return nil
        case 1:
            let item = items[0]
            return (item.name, item.carbsG, EditableFoodItem.servingGrams(from: item.servingSize), item.nutrients)
        default:
            let name = description.trimmingCharacters(in: .whitespacesAndNewlines)
            return (name.isEmpty ? items.map(\.name).joined(separator: ", ") : name,
                    items.reduce(0) { $0 + $1.carbsG },
                    nil,
                    FoodNutrients.total(items.map { ($0.nutrients, $0.carbsG) }).ifAnyKnown)
        }
    }
}
