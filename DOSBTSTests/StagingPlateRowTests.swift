import SwiftUI
import UIKit
import Testing
@testable import DOSBTSApp

@Suite("StagingPlateRow")
struct StagingPlateRowTests {
    @Test("amount change auto-scales carbs when ratio is set")
    func autoScale() {
        var item = EditableFoodItem(name: "Cheerios", carbsG: 22.5, baseServingG: 60, currentAmountG: 60, carbsPerG: 0.375)
        StagingPlateRowLogic.applyAmountChange(item: &item, newAmount: 120)
        #expect(item.currentAmountG == 120)
        #expect(item.carbsG == 45.0)
    }

    @Test("manual carb edit breaks the ratio link")
    func manualOverride() {
        var item = EditableFoodItem(name: "Cheerios", carbsG: 45, baseServingG: 60, currentAmountG: 120, carbsPerG: 0.375)
        StagingPlateRowLogic.applyCarbsChange(item: &item, newCarbs: 50)
        #expect(item.carbsG == 50)
        #expect(item.carbsPerG == nil)
    }

    @Test("typing the same carbs again restores the link to the amount")
    func retypedCarbs() {
        var item = EditableFoodItem(name: "Rice", carbsG: 45, baseServingG: 100, currentAmountG: 100, carbsPerG: 0.45)
        StagingPlateRowLogic.applyCarbsChange(item: &item, newCarbs: 4, ratioBeforeEdit: 0.45)
        #expect(item.carbsPerG == nil)
        StagingPlateRowLogic.applyCarbsChange(item: &item, newCarbs: 45, ratioBeforeEdit: 0.45)
        StagingPlateRowLogic.applyAmountChange(item: &item, newAmount: 200)
        #expect(item.carbsG == 90)
    }

    @Test("amount over 10000 clamps")
    func clampsLargeAmount() {
        var item = EditableFoodItem(name: "Test", carbsG: 0, baseServingG: 100, currentAmountG: 100, carbsPerG: 0.5)
        StagingPlateRowLogic.applyAmountChange(item: &item, newAmount: 50000)
        #expect(item.currentAmountG == 10000)
    }

    @Test("summary text differs by amount presence")
    func summary() {
        let withAmount = EditableFoodItem(name: "Pasta", carbsG: 38, baseServingG: 120, currentAmountG: 120, carbsPerG: nil)
        let withoutAmount = EditableFoodItem(name: "Bacon", carbsG: 2, baseServingG: nil, currentAmountG: nil, carbsPerG: nil)
        #expect(StagingPlateRowLogic.summary(for: withAmount) == "120g · 38g C")
        #expect(StagingPlateRowLogic.summary(for: withoutAmount) == "2g C")
    }
}

// MARK: - Corrections attributed by item, not position (DMNC-1561)

@Suite("StagingPlateCorrections")
struct StagingPlateCorrectionsTests {
    private let original = [
        NutritionItem(name: "Rice", carbsG: 40),
        NutritionItem(name: "Chicken", carbsG: 0),
        NutritionItem(name: "Sauce", carbsG: 8),
    ]

    private func staged(_ name: String, _ carbs: Double, _ index: Int?) -> EditableFoodItem {
        EditableFoodItem(name: name, carbsG: carbs, originalIndex: index, source: index == nil ? .manual : .ai)
    }

    @Test("an untouched plate logs no corrections")
    func untouched() {
        let plate = [staged("Rice", 40, 0), staged("Chicken", 0, 1), staged("Sauce", 8, 2)]
        #expect(StagingPlateCorrections.compute(original: original, staged: plate).isEmpty)
    }

    @Test("a mid-list delete logs exactly one deletion — no shifted renames")
    func midListDelete() {
        // Rice deleted; Chicken and Sauce now sit at positions 0 and 1.
        let plate = [staged("Chicken", 0, 1), staged("Sauce", 8, 2)]
        let corrections = StagingPlateCorrections.compute(original: original, staged: plate)
        #expect(corrections.count == 1)
        #expect(corrections.first?.correctionType == .deleted)
        #expect(corrections.first?.originalName == "Rice")
    }

    @Test("a replacement after a delete is a nameChange against its own original")
    func replaceAfterDelete() {
        let plate = [staged("Chicken", 0, 1), staged("Sweet chili sauce", 15, 2)]
        let corrections = StagingPlateCorrections.compute(original: original, staged: plate)
        let rename = corrections.first { $0.correctionType == .nameChange }
        #expect(rename?.originalName == "Sauce")
        #expect(rename?.correctedName == "Sweet chili sauce")
        #expect(rename?.correctedCarbsG == 15)
        #expect(corrections.filter { $0.correctionType == .deleted }.map(\.originalName) == ["Rice"])
        #expect(corrections.count == 2)
    }

    @Test("carb-only edit is a carbChange; name-only edit keeps correctedCarbs nil")
    func carbAndNameOnly() {
        let plate = [staged("Rice", 55, 0), staged("Grilled chicken", 0, 1), staged("Sauce", 8, 2)]
        let corrections = StagingPlateCorrections.compute(original: original, staged: plate)
        #expect(corrections.count == 2)
        let carb = corrections.first { $0.correctionType == .carbChange }
        #expect(carb?.originalName == "Rice")
        #expect(carb?.correctedCarbsG == 55)
        let rename = corrections.first { $0.correctionType == .nameChange }
        #expect(rename?.correctedName == "Grilled chicken")
        #expect(rename?.correctedCarbsG == nil)
    }

    @Test("rows without an original index are additions, even mid-list")
    func additions() {
        let plate = [staged("Rice", 40, 0), staged("Popcorn", 20, nil), staged("Chicken", 0, 1), staged("Sauce", 8, 2)]
        let corrections = StagingPlateCorrections.compute(original: original, staged: plate)
        #expect(corrections.count == 1)
        #expect(corrections.first?.correctionType == .added)
        #expect(corrections.first?.correctedName == "Popcorn")
        #expect(corrections.first?.correctedCarbsG == 20)
    }

    @Test("reordering rows logs nothing")
    func reorder() {
        let plate = [staged("Sauce", 8, 2), staged("Rice", 40, 0), staged("Chicken", 0, 1)]
        #expect(StagingPlateCorrections.compute(original: original, staged: plate).isEmpty)
    }

    @Test("a duplicated or out-of-range index is treated as an addition")
    func defensiveIndices() {
        let plate = [staged("Rice", 40, 0), staged("Rice copy", 40, 0), staged("Ghost", 1, 9), staged("Chicken", 0, 1), staged("Sauce", 8, 2)]
        let corrections = StagingPlateCorrections.compute(original: original, staged: plate)
        #expect(corrections.map(\.correctionType) == [.added, .added])
    }

    @Test("new provenance fields default to a manual, unattributed row")
    func defaults() {
        let item = EditableFoodItem(name: "x", carbsG: 1)
        #expect(item.originalIndex == nil)
        #expect(item.source == .manual)
    }
}

// MARK: - Row factory + item-scoped AI merge (DMNC-1561)

@Suite("EditableFoodItem factories")
struct EditableFoodItemFactoryTests {
    @Test("a known serving sets amount and the carbs-per-gram link")
    func withServing() {
        let item = EditableFoodItem.make(name: "Cheerios", carbsG: 22.5, servingG: 30, originalIndex: nil, source: .barcode)
        #expect(item.baseServingG == 30)
        #expect(item.currentAmountG == 30)
        #expect(item.carbsPerG == 0.75)
        #expect(item.source == .barcode)
        #expect(item.originalIndex == nil)
    }

    @Test("no (or a zero) serving leaves the portion fields off")
    func withoutServing() {
        for serving in [nil, 0.0] as [Double?] {
            let item = EditableFoodItem.make(name: "Popcorn", carbsG: 20, servingG: serving, originalIndex: 2, source: .history)
            #expect(item.baseServingG == nil)
            #expect(item.currentAmountG == nil)
            #expect(item.carbsPerG == nil)
            #expect(item.originalIndex == 2)
        }
    }

    @Test("serving strings parse grams/ml and reject nonsense")
    func servingGrams() {
        #expect(EditableFoodItem.servingGrams(from: "1 serving (30g)") == 30)
        #expect(EditableFoodItem.servingGrams(from: "per 100g") == 100)
        #expect(EditableFoodItem.servingGrams(from: "250 ml") == 250)
        #expect(EditableFoodItem.servingGrams(from: "a handful") == nil)
        #expect(EditableFoodItem.servingGrams(from: "5000g") == nil)
        #expect(EditableFoodItem.servingGrams(from: nil) == nil)
        #expect(EditableFoodItem.servingGrams(from: "37,5 g") == 37.5)
        #expect(EditableFoodItem.servingGrams(from: "1,000 g") == 1000)
        #expect(EditableFoodItem.servingGrams(from: "1 glass (250 ml)") == 250)
        #expect(EditableFoodItem.servingGrams(from: "1 großer Apfel") == nil)
        #expect(EditableFoodItem.servingGrams(from: "30 grams") == 30)
    }

    private func estimate(_ description: String, _ items: [NutritionItem]) -> NutritionEstimate {
        NutritionEstimate(description: description, items: items, totalCarbsG: 0, confidence: .medium)
    }

    @Test("single-item answer: that item with its serving")
    func singleItemAnswer() {
        let r = estimate("Popcorn", [NutritionItem(name: "Popcorn", carbsG: 20, servingSize: "30g")]).singleRowReplacement
        #expect(r?.name == "Popcorn")
        #expect(r?.carbsG == 20)
        #expect(r?.servingG == 30)
    }

    @Test("multi-item answer: summed carbs under the description, no serving")
    func multiItemAnswer() {
        let r = estimate("Popcorn with butter", [
            NutritionItem(name: "Popcorn", carbsG: 20, servingSize: "30g"),
            NutritionItem(name: "Butter", carbsG: 0.5, servingSize: "10g"),
        ]).singleRowReplacement
        #expect(r?.name == "Popcorn with butter")
        #expect(r?.carbsG == 20.5)
        #expect(r?.servingG == nil)
    }

    @Test("empty answer merges nothing")
    func emptyAnswer() {
        #expect(estimate("?", []).singleRowReplacement == nil)
    }
}

// MARK: - Nutrients of the plate

@Suite("Plate nutrients")
struct PlateNutrientsTests {
    private func item(_ name: String, carbs: Double, serving: Double? = nil, _ nutrients: FoodNutrients?) -> EditableFoodItem {
        .make(name: name, carbsG: carbs, servingG: serving, originalIndex: nil, source: .ai, nutrients: nutrients)
    }

    private let known = FoodNutrients(proteinG: 4, fatG: 2, calories: 200, fiberG: 1, sugarG: 10)

    @Test("the amount scales the nutrients, also after the carbs were corrected")
    func byAmount() {
        var rice = item("Rice", carbs: 40, serving: 100, known)
        StagingPlateRowLogic.applyAmountChange(item: &rice, newAmount: 150)
        #expect(rice.portionNutrients == known.scaled(by: 1.5))
        StagingPlateRowLogic.applyCarbsChange(item: &rice, newCarbs: 45)
        #expect(rice.portionNutrients == known.scaled(by: 1.5))
    }

    @Test("without an amount the carbs scale them; without carbs they stay")
    func byCarbs() {
        var soup = item("Soup", carbs: 20, known)
        soup.carbsG = 40
        #expect(soup.portionNutrients == known.scaled(by: 2))
        var egg = item("Egg", carbs: 0, known)
        egg.carbsG = 1
        #expect(egg.portionNutrients == known)
    }

    @Test("one unknown food makes the total unknown, but no carbs means no sugar")
    func unknown() {
        let egg = item("Egg", carbs: 0, FoodNutrients(proteinG: 6))
        let total = EditableFoodItem.totalNutrients(of: [item("Rice", carbs: 40, known), egg], multiplier: 2)
        #expect(total == FoodNutrients(proteinG: 20, sugarG: 20))
        let typed = item("Bread", carbs: 15, nil)
        #expect(EditableFoodItem.totalNutrients(of: [item("Rice", carbs: 40, known), typed], multiplier: 1) == FoodNutrients())
        #expect(EditableFoodItem.totalNutrients(of: [], multiplier: 1) == FoodNutrients())
    }

    @Test("an empty added row doesn't count, and sugar is never more than the carbs")
    func emptyRowAndClamp() {
        let empty = EditableFoodItem(name: "", carbsG: 0)
        #expect(EditableFoodItem.totalNutrients(of: [item("Rice", carbs: 40, known), empty], multiplier: 1) == known)
        #expect(EditableFoodItem.totalNutrients(of: [item("Rice", carbs: 6, known)], multiplier: 1).sugarG == 6)
    }

    @Test("an emptied amount falls back to the carbs, never to zero")
    func emptiedAmount() {
        var bar = item("Bar", carbs: 20, serving: 30, known)
        StagingPlateRowLogic.applyAmountChange(item: &bar, newAmount: 0)
        StagingPlateRowLogic.applyCarbsChange(item: &bar, newCarbs: 30)
        #expect(bar.portionNutrients == known.scaled(by: 1.5))
    }

    @Test("a repeated meal keeps its nutrients only while its foods are the same")
    func repeatedMeal() {
        let meal = MealEntry(timestamp: Date(), mealDescription: "Pizza and cola", carbsGrams: 100, calories: 900, sugarGrams: 40)
        let original = [NutritionItem(name: "Pizza", carbsG: 60), NutritionItem(name: "Cola", carbsG: 40)]
        let rows = original.enumerated().map {
            EditableFoodItem.make(name: $1.name, carbsG: $1.carbsG, servingG: nil, originalIndex: $0, source: .history)
        }
        func nutrients(_ items: [EditableFoodItem], times multiplier: Double = 1) -> FoodNutrients {
            EditableFoodItem.plateNutrients(of: items, multiplier: multiplier, repeating: meal, stagedFrom: original)
        }
        #expect(nutrients(rows) == FoodNutrients(calories: 900, sugarG: 40))
        #expect(nutrients(rows, times: 0.5) == FoodNutrients(calories: 450, sugarG: 20))
        #expect(nutrients([rows[0]]) == FoodNutrients())
        var smallCola = rows
        smallCola[1].carbsG = 10
        #expect(nutrients(smallCola) == FoodNutrients())
        var replaced = rows
        replaced[1].name = "Apple"
        #expect(nutrients(replaced) == FoodNutrients())
    }

    @Test("a repeated meal without carbs keeps its sugar as it was")
    func repeatedWithoutCarbs() {
        for sugar in [nil, 5] as [Double?] {
            let meal = MealEntry(timestamp: Date(), mealDescription: "Shake", carbsGrams: nil, calories: 100, sugarGrams: sugar)
            let original = meal.toNutritionEstimate(personalFoods: []).items
            let row = EditableFoodItem.make(name: "Shake", carbsG: 0, servingG: nil, originalIndex: 0, source: .history)
            #expect(EditableFoodItem.plateNutrients(of: [row], multiplier: 1, repeating: meal, stagedFrom: original).sugarG == sugar)
        }
    }

    @Test("a picked favourite or past meal brings its nutrients")
    func candidates() {
        let favorite = FavoriteFood(mealDescription: "Yoghurt", carbsGrams: 12, proteinGrams: 8, sugarGrams: 11)
        let candidate = FoodItemCandidateRanker.rank(query: "yog", favorites: [favorite], recents: [], personalFoods: []).first
        #expect(candidate?.nutrients == FoodNutrients(proteinG: 8, sugarG: 11))
    }
}

// MARK: - Entry lock and spoken times

@Suite("Entry lock")
struct EntryLockTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_040) // on a minute

    private func hoursAgo(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }

    @Test("open up to 48 hours, locked from the next minute")
    func boundary() {
        #expect(!EntryLock.isLocked(hoursAgo(0), now: now))
        #expect(!EntryLock.isLocked(hoursAgo(48), now: now.addingTimeInterval(59)))
        #expect(EntryLock.isLocked(hoursAgo(48), now: now.addingTimeInterval(60)))
        #expect(!EntryLock.isLocked(now.addingTimeInterval(3600), now: now))
    }

    @Test("a new time lies in the last 48 hours; a planned dose may stay ahead")
    func allowedTimes() {
        #expect(EntryLock.allowedTimes(for: hoursAgo(5), now: now) == hoursAgo(48) ... now)
        let planned = now.addingTimeInterval(1800)
        #expect(EntryLock.allowedTimes(for: planned, now: now).upperBound == planned)
    }

    @Test("Siri says the day of a late dose, and a basal lasts a day")
    func lateDose() {
        let calendar = Calendar.current
        let noon = calendar.startOfDay(for: now).addingTimeInterval(12 * 3600)
        #expect(SpokenStatus.time(noon.addingTimeInterval(-3600), now: noon).hasPrefix("today at "))
        #expect(SpokenStatus.time(noon.addingTimeInterval(-20 * 3600), now: noon).hasPrefix("yesterday at "))
        #expect(SpokenStatus.time(noon.addingTimeInterval(-40 * 3600), now: noon).hasPrefix("on "))

        let basal = InsulinDelivery.logged(units: 20, type: .basal, at: now)
        #expect(basal.ends.timeIntervalSince(basal.starts) == 24 * 3600)
        let bolus = InsulinDelivery.logged(units: 2, type: .correctionBolus, at: now)
        #expect(bolus.ends == bolus.starts)
    }
}

// MARK: - DecimalField

@Suite("Decimal field")
@MainActor
struct DecimalFieldTests {
    @Observable final class Box { var value: Double?; init(_ value: Double?) { self.value = value } }

    private struct Host: View {
        @Bindable var box: Box
        var emptyValue: Double?
        var body: some View { DecimalField(value: $box.value, emptyValue: emptyValue) }
    }

    private func textField(in view: UIView) -> UITextField? {
        (view as? UITextField) ?? view.subviews.lazy.compactMap { textField(in: $0) }.first
    }

    /// Types without ever leaving the field, as before a tap on a toolbar button.
    private func type(_ texts: [String], into box: Box, emptyValue: Double? = nil) async throws -> String {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Host(box: box, emptyValue: emptyValue))
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(200))
        let field = try #require(textField(in: window))
        for text in texts {
            field.text = text
            field.sendActions(for: .editingChanged)
            try await Task.sleep(for: .milliseconds(100))
        }
        return field.text ?? ""
    }

    @Test("every keystroke reaches the value")
    func commitsWhileTyping() async throws {
        let box = Box(20)
        _ = try await type(["4", "45"], into: box)
        #expect(box.value == 45)
    }

    @Test("showing a rounded number leaves the number alone")
    func displayDoesNotRound() async throws {
        let box = Box(22.333)
        _ = try await type([], into: box)
        #expect(box.value == 22.333)
    }

    @Test("an emptied field writes its empty value and stays empty")
    func emptied() async throws {
        let box = Box(20)
        #expect(try await type([""], into: box, emptyValue: 0) == "")
        #expect(box.value == 0)
        let optional = Box(20)
        _ = try await type([""], into: optional)
        #expect(optional.value == nil)
    }

    @Test("a second separator is not accepted, so it can't drop the number")
    func secondSeparator() async throws {
        let box = Box(nil)
        #expect(try await type(["12,5", "12,5,"], into: box) == "12,5")
        #expect(box.value == 12.5)
        let small = Box(nil)
        _ = try await type([",", ",5"], into: small)
        #expect(small.value == 0.5)
    }

    @Test("shows the locale's decimal separator")
    func separator() {
        #expect(DecimalField.text(for: 37.5, locale: Locale(identifier: "de_DE")) == "37,5")
        #expect(DecimalField.text(for: 37.5, locale: Locale(identifier: "en_US")) == "37.5")
        #expect(DecimalField.text(for: nil) == "")
    }
}
