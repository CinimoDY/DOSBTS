//
//  FoodQuickAdd.swift
//  DOSBTS
//
//  "popcorn 40" → popcorn, 40g of carbs (DMNC-1784).
//

import Foundation

/// A food and its carbs read from one line of text: a name, then a number with
/// an optional gram or carb unit at the very end.
///
/// Deliberately strict, because the result is logged with one tap. The number
/// needs a space before it ("vitamin b12" is a name), any other unit makes it
/// part of the name ("coke 330ml"), and a large amount is refused, because
/// "milk 200" more likely means the glass than 200g of carbs.
struct FoodQuickAdd: Equatable {
    static let maxCarbs: Double = 150

    let name: String
    let carbs: Double

    /// "40g", or "12.5g" when the amount isn't whole.
    var carbsLabel: String {
        "\(carbs.formatted(.number.precision(.fractionLength(0...1))))g"
    }

    static func parse(_ text: String) -> FoodQuickAdd? {
        let pattern = /^(.*\S)\s+(\d{1,3}(?:[.,]\d)?)\s*(?:g|gr|gram|grams|gramm)?\s*(?:carbs|carb|kh)?$/.ignoresCase()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = trimmed.wholeMatch(of: pattern) else { return nil }

        let name = String(match.1).trimmingCharacters(in: CharacterSet(charactersIn: " ,:-"))
        guard name.contains(where: \.isLetter),
              let carbs = Double(match.2.replacingOccurrences(of: ",", with: ".")),
              carbs <= maxCarbs else { return nil }
        return FoodQuickAdd(name: String(name.prefix(200)), carbs: carbs)
    }

    /// What to look up for `text`: just the name when it ends in an amount, so
    /// "popcorn 40" still finds the popcorn eaten before.
    static func searchText(for text: String) -> String {
        parse(text)?.name ?? text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
