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
            guard state.appleHealthExport, service.value.healthStoreAvailable else {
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

    var requiredPermissions: Set<HKSampleType> {
        Set([glucoseType, insulinType, carbType, proteinType, fatType, calorieType, fiberType])
    }

    /// Sugar came later, so an install that already exports hasn't been asked for it. It
    /// stays out of `requiredPermissions`: a reading exported in the background would then
    /// ask, where iOS can't show the question, and glucose would stop reaching Health.
    var allPermissions: Set<HKSampleType> {
        requiredPermissions.union([sugarType])
    }
    
    var healthStoreAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }
    
    func requestAccess(completionHandler: @escaping AppleHealthExportHandler) {
        guard let healthStore = healthStore else {
            return
        }
        
        healthStore.requestAuthorization(toShare: allPermissions, read: nil) { granted, error in
            if granted, error == nil {
                completionHandler(true)
            } else {
                completionHandler(false)
            }
        }
    }
    
    func addGlucose(glucoseValues: [any Glucose]) {
        guard let healthStore = healthStore else {
            return
        }
        
        healthStore.requestAuthorization(toShare: requiredPermissions, read: nil) { granted, error in
            guard granted else {
                DirectLog.info("Guard: HKHealthStore.requestAuthorization failed, error: \(error?.localizedDescription)")
                return
            }
            
            let healthGlucoseValues = glucoseValues.map { glucose in
                HKQuantitySample(
                    type: self.glucoseType,
                    quantity: HKQuantity(unit: .milligramsPerDeciliter, doubleValue: Double(glucose.glucoseValue)),
                    start: glucose.timestamp,
                    end: glucose.timestamp,
                    metadata: [
                        HKMetadataKeyExternalUUID: glucose.id.uuidString,
                        HKMetadataKeySyncIdentifier: glucose.id.uuidString,
                        HKMetadataKeySyncVersion: 1
                    ]
                )
            }.compactMap { $0 }
            
            guard !healthGlucoseValues.isEmpty else {
                return
            }
            
            healthStore.save(healthGlucoseValues) { success, error in
                if !success {
                    DirectLog.info("Guard: Writing data to apple health store failed, error: \(error?.localizedDescription)")
                }
            }
        }
    }
    
    func addMealNutrition(meals: [MealEntry], completion: @escaping () -> Void = {}) {
        guard let healthStore = healthStore else {
            completion()
            return
        }

        guard !meals.isEmpty else {
            completion()
            return
        }

        // Middlewares and `deleteMealNutrition` call this on the main thread.
        let isActive = MainActor.assumeIsolated { UIApplication.shared.applicationState == .active }
        let asksForSugar = isActive && meals.contains { $0.sugarGrams != nil && !$0.isImported }

        healthStore.requestAuthorization(toShare: asksForSugar ? allPermissions : requiredPermissions, read: nil) { granted, error in
            // Sugar left unanswered must not cost the meal its other nutrients.
            guard granted || asksForSugar else {
                DirectLog.info("Guard: HKHealthStore.requestAuthorization failed, error: \(error?.localizedDescription)")
                completion()
                return
            }

            // One sample that isn't allowed makes Health refuse all of them.
            let samples = meals.flatMap { $0.toHealthNutritionSamples() }
                .filter { healthStore.authorizationStatus(for: $0.sampleType) == .sharingAuthorized }

            guard !samples.isEmpty else {
                completion()
                return
            }

            healthStore.save(samples) { success, error in
                if !success {
                    DirectLog.info("Guard: Writing nutrition data to apple health store failed, error: \(error?.localizedDescription)")
                }
                completion()
            }
        }
    }

    /// Delete-then-add of every nutrition sample keyed to this entry id
    /// (count-mode ADD / UNDO rewrite an existing entry in place).
    func replaceMealNutrition(meal: MealEntry) {
        deleteMealNutrition(meal: meal) {
            self.addMealNutrition(meals: [meal])
        }
    }

    func deleteMealNutrition(meal: MealEntry, completion: @escaping () -> Void = {}) {
        guard let healthStore = healthStore else {
            return
        }

        healthStore.requestAuthorization(toShare: requiredPermissions, read: nil) { granted, error in
            guard granted else {
                DirectLog.info("Guard: HKHealthStore.requestAuthorization failed, error: \(error?.localizedDescription)")
                return
            }

            let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [meal.id.uuidString])
            let types: [HKQuantityType] = [self.carbType, self.proteinType, self.fatType, self.calorieType, self.fiberType, self.sugarType]
            let group = DispatchGroup()

            for type in types {
                group.enter()
                healthStore.deleteObjects(of: type, predicate: predicate) { success, _, error in
                    if !success {
                        DirectLog.info("Guard: Deleting nutrition data in apple health store failed, error: \(error?.localizedDescription)")
                    }
                    group.leave()
                }
            }

            group.notify(queue: .main, execute: completion)
        }
    }

    func deleteGlucose(glucose: any Glucose) {
        guard let healthStore = healthStore else {
            return
        }
        
        healthStore.requestAuthorization(toShare: requiredPermissions, read: nil) { granted, error in
            guard granted else {
                DirectLog.info("Guard: HKHealthStore.requestAuthorization failed, error: \(error?.localizedDescription)")
                return
            }
            
            healthStore.deleteObjects(of: self.glucoseType, predicate: HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier,
                                                                                                   allowedValues: [glucose.id.uuidString])) { success, numberDeleted, error in
                if !success {
                    DirectLog.info("Guard: Deleting glucose data in apple health store failed, error: \(error?.localizedDescription)")
                    return
                }

                DirectLog.info("Deleted \(numberDeleted) glucose records from HealthKit")
            }
        }
    }
    
    func addInsulinDelivery(insulinDeliveryValues: [InsulinDelivery], completion: @escaping () -> Void = {}) {
        guard let healthStore = healthStore else {
            completion()
            return
        }
        
        healthStore.requestAuthorization(toShare: requiredPermissions, read: nil) { granted, error in
            guard granted else {
                DirectLog.info("Guard: HKHealthStore.requestAuthorization failed, error: \(error?.localizedDescription)")
                completion()
                return
            }
            
            let healthInsulinDeliveryValues = insulinDeliveryValues.map { insulinDelivery in
                HKQuantitySample(
                    type: self.insulinType,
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
            }.compactMap { $0 }
            
            guard !healthInsulinDeliveryValues.isEmpty else {
                completion()
                return
            }
            
            healthStore.save(healthInsulinDeliveryValues) { success, error in
                if !success {
                    DirectLog.info("Guard: Writing insulin data to apple health store failed, error: \(error?.localizedDescription)")
                }
                completion()
            }
        }
    }
    
    /// Delete-then-add, like `replaceMealNutrition`.
    func replaceInsulinDelivery(insulinDelivery: InsulinDelivery) {
        deleteInsulinDelivery(insulinDelivery: insulinDelivery) {
            self.addInsulinDelivery(insulinDeliveryValues: [insulinDelivery])
        }
    }

    func deleteInsulinDelivery(insulinDelivery: InsulinDelivery, completion: @escaping () -> Void = {}) {
        guard let healthStore = healthStore else {
            return
        }
        
        healthStore.requestAuthorization(toShare: requiredPermissions, read: nil) { granted, error in
            guard granted else {
                DirectLog.info("Guard: HKHealthStore.requestAuthorization failed, error: \(error?.localizedDescription)")
                return
            }
            
            healthStore.deleteObjects(of: self.insulinType, predicate: HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier,
                                                                                                   allowedValues: [insulinDelivery.id.uuidString])) { success, numberDeleted, error in
                if !success {
                    DirectLog.info("Guard: Deleting insulin data in apple health store failed, error: \(error?.localizedDescription)")
                } else {
                    DirectLog.info("Deleted \(numberDeleted) insulin delivery records from HealthKit")
                }

                // Also after a failure: a dose that was never exported must still be added.
                completion()
            }
        }
    }
    
    // MARK: Private
    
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
