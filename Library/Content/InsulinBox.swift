//
//  InsulinBox.swift
//  DOSBTS
//
//  What an insulin box beside the chart shows, and how wide it is (DMNC-1855).
//

import CoreGraphics

/// Units of one kind of insulin in a box. Corrections count as bolus.
struct DoseAmount: Equatable {
    let type: EventMarkerType
    let units: Double

    /// The unit is part of the text, so it can't end up on another line.
    var label: String { "\(units.asInsulin())U" }
}

enum InsulinBox {
    static let padding: CGFloat = 5
    static let iconWidth: CGFloat = 12
    static let iconGap: CGFloat = 3
    /// Between bolus and basal in one box.
    static let amountGap: CGFloat = 8

    static func width(_ group: ConsolidatedMarkerGroup) -> CGFloat {
        let amounts = group.doseAmounts
        let content = amounts.reduce(0) { $0 + iconWidth + iconGap + LaneSlot.textWidth($1.label) }
        return 2 * padding + content + amountGap * CGFloat(max(0, amounts.count - 1))
    }
}

extension ConsolidatedMarkerGroup {
    /// Bolus first, then basal; a kind without a dose is left out.
    var doseAmounts: [DoseAmount] {
        func amount(_ type: EventMarkerType, _ isIncluded: (EventMarkerType) -> Bool) -> DoseAmount? {
            let doses = markers.filter { isIncluded($0.type) }
            return doses.isEmpty ? nil : DoseAmount(type: type, units: doses.reduce(0) { $0 + $1.rawValue })
        }
        return [amount(.bolus) { $0 == .bolus || $0 == .correction }, amount(.basal) { $0 == .basal }].compactMap { $0 }
    }
}
