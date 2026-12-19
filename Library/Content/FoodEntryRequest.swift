//
//  FoodEntryRequest.swift
//  DOSBTS
//

import Foundation

/// Where Log Meal should start when Siri opened it.
struct FoodEntryRequest: Equatable {
    enum Kind: Equatable {
        case photo
        case barcode
        case estimate(String)
    }

    let kind: Kind
    var requestedAt = Date()

    /// A low prompt can take the screen first. Opening Log Meal much later must not
    /// start the camera, or a paid estimate, out of nowhere.
    func isCurrent(now: Date = Date()) -> Bool {
        now.timeIntervalSince(requestedAt) < 60
    }
}
