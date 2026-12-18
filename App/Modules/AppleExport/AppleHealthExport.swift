//
//  AppleHealth.swift
//  DOSBTS
//

import Combine
import Foundation
import HealthKit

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

    var requiredPermissions: Set<HKSampleType> {
        Set([glucoseType, insulinType, carbType, proteinType, fatType, calorieType, fiberType])
    }
    
    var healthStoreAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }
    
    func requestAccess(completionHandler: @escaping AppleHealthExportHandler) {
        guard let healthStore = healthStore else {
            return
        }
        
        healthStore.requestAuthorization(toShare: requiredPermissions, read: nil) { granted, error in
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
    
    func addMealNutrition(meals: [MealEntry]) {
        guard let healthStore = healthStore else {
            return
        }

        guard !meals.isEmpty else { return }

        healthStore.requestAuthorization(toShare: requiredPermissions, read: nil) { granted, error in
            guard granted else {
                DirectLog.info("Guard: HKHealthStore.requestAuthorization failed, error: \(error?.localizedDescription)")
                return
            }

            var samples: [HKQuantitySample] = []

            for meal in meals {
                let metadata: [String: Any] = [
                    HKMetadataKeyExternalUUID: meal.id.uuidString,
                    HKMetadataKeySyncIdentifier: meal.id.uuidString,
                    HKMetadataKeySyncVersion: 1,
                    HKMetadataKeyFoodType: meal.mealDescription,
                    HKMetadataKeyWasUserEntered: true,
                ]

                if let carbs = meal.carbsGrams {
                    samples.append(HKQuantitySample(
                        type: self.carbType,
                        quantity: HKQuantity(unit: .gram(), doubleValue: carbs),
                        start: meal.timestamp, end: meal.timestamp,
                        metadata: metadata
                    ))
                }

                if let protein = meal.proteinGrams {
                    samples.append(HKQuantitySample(
                        type: self.proteinType,
                        quantity: HKQuantity(unit: .gram(), doubleValue: protein),
                        start: meal.timestamp, end: meal.timestamp,
                        metadata: metadata
                    ))
                }

                if let fat = meal.fatGrams {
                    samples.append(HKQuantitySample(
                        type: self.fatType,
                        quantity: HKQuantity(unit: .gram(), doubleValue: fat),
                        start: meal.timestamp, end: meal.timestamp,
                        metadata: metadata
                    ))
                }

                if let cal = meal.calories {
                    samples.append(HKQuantitySample(
                        type: self.calorieType,
                        quantity: HKQuantity(unit: .kilocalorie(), doubleValue: cal),
                        start: meal.timestamp, end: meal.timestamp,
                        metadata: metadata
                    ))
                }

                if let fiber = meal.fiberGrams {
                    samples.append(HKQuantitySample(
                        type: self.fiberType,
                        quantity: HKQuantity(unit: .gram(), doubleValue: fiber),
                        start: meal.timestamp, end: meal.timestamp,
                        metadata: metadata
                    ))
                }
            }

            guard !samples.isEmpty else { return }

            healthStore.save(samples) { success, error in
                if !success {
                    DirectLog.info("Guard: Writing nutrition data to apple health store failed, error: \(error?.localizedDescription)")
                }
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
            let types: [HKQuantityType] = [self.carbType, self.proteinType, self.fatType, self.calorieType, self.fiberType]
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
    
    func addInsulinDelivery(insulinDeliveryValues: [InsulinDelivery]) {
        guard let healthStore = healthStore else {
            return
        }
        
        healthStore.requestAuthorization(toShare: requiredPermissions, read: nil) { granted, error in
            guard granted else {
                DirectLog.info("Guard: HKHealthStore.requestAuthorization failed, error: \(error?.localizedDescription)")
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
                return
            }
            
            healthStore.save(healthInsulinDeliveryValues) { success, error in
                if !success {
                    DirectLog.info("Guard: Writing insulin data to apple health store failed, error: \(error?.localizedDescription)")
                }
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
