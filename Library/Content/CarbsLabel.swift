//
//  CarbsLabel.swift
//  DOSBTS
//

import Foundation

extension ConsolidatedMarkerGroup {
    var carbs: Double { markers.reduce(0) { $0 + $1.rawValue } }

    /// `60g`, `?g` or `40g+?`: unknown carbs never read as 0.
    var carbsLabel: String {
        let known = markers.filter { !$0.isUnquantified }
        if known.isEmpty { return "?g" }
        return "\(Int(carbs.rounded()))g" + (known.count < markers.count ? "+?" : "")
    }
}
