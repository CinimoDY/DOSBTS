//
//  AppleHealth.swift
//  DOSBTS
//

import Combine
import Foundation
import HealthKit
import UIKit

func appleHealthExportMiddleware() -> Middleware<DirectState, DirectAction> {
    return appleHealthExportMiddleware(service: LazyService<AppleHealthExportService>(initialization: {
        AppleHealthExportService()
    }))
}

private func appleHealthExportMiddleware(service: LazyService<AppleHealthExportService>) -> Middleware<DirectState, DirectAction> {
    return { state, action, _ in
        switch action {
        case .requestAppleHealthAccess(enabled: let enabled):
            if enabled {
                if !service.value.healthStoreAvailable {
                    break
                }
                
                return Future<DirectAction, DirectError> { promise in
                    service.value.requestAccess { granted in
                        if !granted {
                            promise(.failure(.withMessage("Apple Health access declined")))
                            
                        } else {
                            promise(.success(.setAppleHealthExport(enabled: true)))
                        }
                    }
                }.eraseToAnyPublisher()
            } else {
                return Just(DirectAction.setAppleHealthExport(enabled: false))
                    .setFailureType(to: DirectError.self)
                    .eraseToAnyPublisher()
            }
            
        case .addBloodGlucose(glucoseValues: let glucoseValues):
            guard state.appleHealthExport else {
                DirectLog.info("Guard: state.appleHealth is false")
                break
            }
            
            guard service.value.healthStoreAvailable else {
                DirectLog.info("Guard: HKHealthStore.isHealthDataAvailable is false")
                break
            }
            
            service.value.addGlucose(glucoseValues: glucoseValues)
            
        case .deleteBloodGlucose(glucose: let glucose):
            guard state.appleHealthExport else {
                DirectLog.info("Guard: state.appleHealth is false")
                break
            }
            
            guard service.value.healthStoreAvailable else {
                DirectLog.info("Guard: HKHealthStore.isHealthDataAvailable is false")
                break
            }
            
            service.value.deleteGlucose(glucose: glucose)
            
        case .addInsulinDelivery(insulinDeliveryValues: let insulinDeliveryValues):
            guard state.appleHealthExport else {
                DirectLog.info("Guard: state.appleHealth is false")
                break
            }
            
            guard service.value.healthStoreAvailable else {
                DirectLog.info("Guard: HKHealthStore.isHealthDataAvailable is false")
                break
            }
            
            service.value.addInsulinDelivery(insulinDeliveryValues: insulinDeliveryValues)
            
        case .deleteInsulinDelivery(insulinDelivery: let insulinDelivery):
            guard state.appleHealthExport else {
                DirectLog.info("Guard: state.appleHealth is false")
                break
            }
            
            guard service.value.healthStoreAvailable else {
                DirectLog.info("Guard: HKHealthStore.isHealthDataAvailable is false")
                break
            }
            
            service.value.deleteInsulinDelivery(insulinDelivery: insulinDelivery)
            
        case .updateInsulinDelivery(insulinDelivery: let insulinDelivery),
             .restoreInsulinDelivery(insulinDelivery: let insulinDelivery):
            guard state.appleHealthExport else {
                break
            }

            guard service.value.healthStoreAvailable else {
                break
            }

            service.value.replaceInsulinDelivery(insulinDelivery: insulinDelivery)

        case .addMealEntry(mealEntryValues: let mealEntryValues):
            guard state.appleHealthExport else {
                break
            }

            guard service.value.healthStoreAvailable else {
                break
            }

            service.value.addMealNutrition(meals: mealEntryValues)

        // Siri may run this in the background, where the app is suspended soon after.
        case .exportInsulinStoredOutsideStore(insulinDelivery: let insulinDelivery):
            guard state.appleHealthExport, service.value.healthStoreAvailable else {
                break
            }

            service.value.addInsulinDelivery(insulinDeliveryValues: [insulinDelivery], completion: keepAppRunning())

        case .exportMealStoredOutsideStore(mealEntry: let mealEntry):
            guard state.appleHealthExport, service.value.healthStoreAvailable else {
                break
            }

            service.value.addMealNutrition(meals: [mealEntry], completion: keepAppRunning())

        case .updateMealEntry(mealEntry: let mealEntry):
            guard state.appleHealthExport else {
                break
            }

            guard service.value.healthStoreAvailable else {
                break
            }

            service.value.replaceMealNutrition(meal: mealEntry)

        case .deleteMealEntry(mealEntry: let mealEntry):
            guard state.appleHealthExport else {
                break
            }

            guard service.value.healthStoreAvailable else {
                break
            }

            service.value.deleteMealNutrition(meal: mealEntry)

        // Undo of a swipe-delete: the delete removed the sample, so put it back.
        case .restoreBloodGlucose(glucose: let glucose):
            guard state.appleHealthExport, !glucose.isImported, service.value.healthStoreAvailable else {
                break
            }

            service.value.addGlucose(glucoseValues: [glucose])

        case .restoreSensorGlucose(glucose: let glucose):
            guard state.appleHealthExport, service.value.healthStoreAvailable else {
                break
            }

            service.value.addGlucose(glucoseValues: [glucose])

        case .addSensorGlucose(glucoseValues: let glucoseValues):
            guard state.appleHealthExport else {
                DirectLog.info("Guard: state.appleHealth is false")
                break
            }
            
            guard service.value.healthStoreAvailable else {
                DirectLog.info("Guard: HKHealthStore.isHealthDataAvailable is false")
                break
            }
            
            service.value.addGlucose(glucoseValues: glucoseValues)
            
        case .deleteSensorGlucose(glucose: let glucose):
            guard state.appleHealthExport else {
                DirectLog.info("Guard: state.appleHealth is false")
                break
            }
            
            guard service.value.healthStoreAvailable else {
                DirectLog.info("Guard: HKHealthStore.isHealthDataAvailable is false")
                break
            }
            
            service.value.deleteGlucose(glucose: glucose)
            
        default:
            break
        }
        
        return Empty().eraseToAnyPublisher()
    }
}

/// Asks for background time until the returned closure is called. Main thread only, like every middleware.
private func keepAppRunning() -> () -> Void {
    let time = MainActor.assumeIsolated {
        BackgroundTime(UIApplication.shared, name: "Apple Health export")
    }
    return {
        Task { @MainActor in time.end() }
    }
}

// MARK: - AppleHealthService

typealias AppleHealthExportHandler = (_ granted: Bool) -> Void

// MARK: - HealthExportTypes

enum HealthExportTypes {
    /// Everything the app writes. A type added here is asked for in the Apple Health settings.
    static let all = Set<HKSampleType>([
        HKQuantityType(.bloodGlucose),
        HKQuantityType(.insulinDelivery),
        HKQuantityType(.dietaryCarbohydrates),
        HKQuantityType(.dietaryProtein),
        HKQuantityType(.dietaryFatTotal),
        HKQuantityType(.dietaryEnergyConsumed),
        HKQuantityType(.dietaryFiber),
        HKQuantityType(.dietarySugar),
    ])
}

// MARK: - AppleHealthExportService

private class AppleHealthExportService {
    // MARK: Lifecycle
    
    init() {
        DirectLog.info("Create AppleHealthExportService")
    }
    
    // MARK: Internal
    
    var glucoseType: HKQuantityType {
        HKObjectType.quantityType(forIdentifier: .bloodGlucose)!
    }
    
    var insulinType: HKQuantityType {
        HKObjectType.quantityType(forIdentifier: .insulinDelivery)!
    }
    
    var carbType: HKQuantityType {
        HKObjectType.quantityType(forIdentifier: .dietaryCarbohydrates)!
    }

    var proteinType: HKQuantityType {
        HKObjectType.quantityType(forIdentifier: .dietaryProtein)!
    }

    var fatType: HKQuantityType {
        HKObjectType.quantityType(forIdentifier: .dietaryFatTotal)!
    }

    var calorieType: HKQuantityType {
        HKObjectType.quantityType(forIdentifier: .dietaryEnergyConsumed)!
    }

    var fiberType: HKQuantityType {
        HKObjectType.quantityType(forIdentifier: .dietaryFiber)!
    }

    var sugarType: HKQuantityType {
        HKObjectType.quantityType(forIdentifier: .dietarySugar)!
    }

    var healthStoreAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }
    
    func requestAccess(completionHandler: @escaping AppleHealthExportHandler) {
        guard let healthStore = healthStore else {
            return
        }
        
        healthStore.requestAuthorization(toShare: HealthExportTypes.all, read: nil) { granted, error in
            if granted, error == nil {
                completionHandler(true)
            } else {
                completionHandler(false)
            }
        }
    }
    
    // Writing never asks for permission: `requestAuthorization` shows its question for as long
    // as one type is unanswered, so every logged entry brought it back. The Apple Health
    // settings ask (`.completeAppleHealthAccess`).

    func addGlucose(glucoseValues: [any Glucose]) {
        save(glucoseValues.map { glucose in
            HKQuantitySample(
                type: glucoseType,
                quantity: HKQuantity(unit: .milligramsPerDeciliter, doubleValue: Double(glucose.glucoseValue)),
                start: glucose.timestamp,
                end: glucose.timestamp,
                metadata: [
                    HKMetadataKeyExternalUUID: glucose.id.uuidString,
                    HKMetadataKeySyncIdentifier: glucose.id.uuidString,
                    HKMetadataKeySyncVersion: 1
                ]
            )
        })
    }

    func addMealNutrition(meals: [MealEntry], completion: @escaping () -> Void = {}) {
        save(meals.flatMap { $0.toHealthNutritionSamples() }, completion: completion)
    }

    /// Delete-then-add of every nutrition sample keyed to this entry id
    /// (count-mode ADD / UNDO rewrite an existing entry in place).
    func replaceMealNutrition(meal: MealEntry) {
        deleteMealNutrition(meal: meal) {
            self.addMealNutrition(meals: [meal])
        }
    }

    func deleteMealNutrition(meal: MealEntry, completion: @escaping () -> Void = {}) {
        delete(meal.id, of: [carbType, proteinType, fatType, calorieType, fiberType, sugarType], completion: completion)
    }

    func deleteGlucose(glucose: any Glucose) {
        delete(glucose.id, of: [glucoseType])
    }

    func addInsulinDelivery(insulinDeliveryValues: [InsulinDelivery], completion: @escaping () -> Void = {}) {
        save(insulinDeliveryValues.map { insulinDelivery in
            HKQuantitySample(
                type: insulinType,
                quantity: HKQuantity(unit: .internationalUnit(), doubleValue: Double(insulinDelivery.units)),
                start: insulinDelivery.starts,
                end: insulinDelivery.ends,
                metadata: [
                    HKMetadataKeyExternalUUID: insulinDelivery.id.uuidString,
                    HKMetadataKeySyncIdentifier: insulinDelivery.id.uuidString,
                    HKMetadataKeySyncVersion: 1,
                    HKMetadataKeyInsulinDeliveryReason: insulinDelivery.type.hkInsulinDeliveryReason().rawValue,
                    HKMetadataKeyWasUserEntered: true
                ]
            )
        }, completion: completion)
    }

    /// Delete-then-add, like `replaceMealNutrition`.
    func replaceInsulinDelivery(insulinDelivery: InsulinDelivery) {
        deleteInsulinDelivery(insulinDelivery: insulinDelivery) {
            self.addInsulinDelivery(insulinDeliveryValues: [insulinDelivery])
        }
    }

    func deleteInsulinDelivery(insulinDelivery: InsulinDelivery, completion: @escaping () -> Void = {}) {
        delete(insulinDelivery.id, of: [insulinType], completion: completion)
    }

    // MARK: Private

    private func isAllowed(_ type: HKSampleType) -> Bool {
        healthStore?.authorizationStatus(for: type) == .sharingAuthorized
    }

    /// One sample that isn't allowed makes Health refuse all of them, so those are left out.
    private func save(_ samples: [HKQuantitySample], completion: @escaping () -> Void = {}) {
        let allowed = samples.filter { isAllowed($0.sampleType) }
        if allowed.count < samples.count {
            DirectLog.info("Guard: \(samples.count - allowed.count) of \(samples.count) samples not allowed in Apple Health")
        }

        guard let healthStore, !allowed.isEmpty else {
            completion()
            return
        }

        healthStore.save(allowed) { success, error in
            if !success {
                DirectLog.info("Guard: Writing data to apple health store failed, error: \(error?.localizedDescription)")
            }
            completion()
        }
    }

    /// `completion` also runs after a failure: an entry that was never exported must still be added.
    private func delete(_ id: UUID, of types: [HKQuantityType], completion: @escaping () -> Void = {}) {
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [id.uuidString])
        let group = DispatchGroup()

        for type in types where isAllowed(type) {
            group.enter()
            healthStore?.deleteObjects(of: type, predicate: predicate) { success, _, error in
                if !success {
                    DirectLog.info("Guard: Deleting data in apple health store failed, error: \(error?.localizedDescription)")
                }
                group.leave()
            }
        }

        group.notify(queue: .main, execute: completion)
    }

    private lazy var healthStore: HKHealthStore? = {
        if HKHealthStore.isHealthDataAvailable() {
            return HKHealthStore()
        }
        
        return nil
    }()
}

// Internal (not fileprivate) so the tests can reach it via @testable import.
extension MealEntry {
    /// The samples to write for this meal; none when it came from Apple Health.
    /// Every export path (add, edit, undo) goes through here.
    func toHealthNutritionSamples() -> [HKQuantitySample] {
        guard !isImported else {
            return []
        }

        let metadata: [String: Any] = [
            HKMetadataKeyExternalUUID: id.uuidString,
            HKMetadataKeySyncIdentifier: id.uuidString,
            HKMetadataKeySyncVersion: 1,
            HKMetadataKeyFoodType: mealDescription,
            HKMetadataKeyWasUserEntered: true,
        ]

        let nutrients: [(HKQuantityTypeIdentifier, HKUnit, Double?)] = [
            (.dietaryCarbohydrates, .gram(), carbsGrams),
            (.dietaryProtein, .gram(), proteinGrams),
            (.dietaryFatTotal, .gram(), fatGrams),
            (.dietaryEnergyConsumed, .kilocalorie(), calories),
            (.dietaryFiber, .gram(), fiberGrams),
            (.dietarySugar, .gram(), sugarGrams),
        ]

        return nutrients.compactMap { identifier, unit, value in
            value.map {
                HKQuantitySample(
                    type: HKQuantityType(identifier),
                    quantity: HKQuantity(unit: unit, doubleValue: $0),
                    start: timestamp, end: timestamp,
                    metadata: metadata
                )
            }
        }
    }
}

private extension HKUnit {
    static let milligramsPerDeciliter: HKUnit = HKUnit.gramUnit(with: .milli).unitDivided(by: .literUnit(with: .deci))
}


private extension InsulinType {
    
    func hkInsulinDeliveryReason() -> HKInsulinDeliveryReason {
        switch self {
        case .basal:
            return .basal
        case .mealBolus:
            return .bolus
        case .correctionBolus:
            return .bolus
        case .snackBolus:
            return .bolus
        }
    }
}
