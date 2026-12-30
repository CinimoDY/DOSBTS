//
//  GlucoseLevel.swift
//  DOSBTS
//

import SwiftUI

/// Where a glucose value stands, in mg/dL. The colour changes only at a limit: green is
/// the whole range between the user's own alarm limits, so a change always means something.
enum GlucoseLevel: String {
    case low, inRange, high, veryHigh

    static let veryHighLimit = 250

    init(_ value: Int, low: Int, high: Int) {
        if value < low {
            self = .low
        } else if value <= high {
            self = .inRange
        } else {
            self = value <= Self.veryHighLimit ? .high : .veryHigh
        }
    }

    var color: Color {
        switch self {
        case .low, .veryHigh: return AmberTheme.cgaRed
        case .inRange: return AmberTheme.cgaGreen
        case .high: return AmberTheme.amber
        }
    }
}
