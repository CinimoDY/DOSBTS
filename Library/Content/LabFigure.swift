//
//  LabFigure.swift
//  DOSBTS
//
//  Chart Lab (DMNC-1500 / P5): a number the lab is allowed to show.
//
//  The whole type exists for one invariant: it CANNOT be constructed without
//  its sample size. There is exactly one initializer and `n` has no default, so
//  "a number without its n" is a compile error rather than a review comment —
//  the same discipline Ratio Lab enforces by hand (`RatioLabView.swift:23-26`).
//
//  `value` is mg/dL, the app's internal unit; the view converts it at render, so
//  a converted number never meets a second converter.
//

import Foundation

// MARK: - LabFigure

struct LabFigure: Equatable, Codable {
    // MARK: Lifecycle

    /// The ONLY initializer. `n` is required and has no default: a lab number
    /// cannot exist without the sample it came from.
    init(kind: Kind, value: Double, unit: String, n: Int, window: DateInterval? = nil) {
        self.kind = kind
        self.value = value
        self.unit = unit
        self.n = n
        self.window = window
    }

    // MARK: Internal

    enum Kind: String, Codable {
        /// A change in glucose (mg/dL).
        case delta
        /// A glucose value (mg/dL).
        case glucose
    }

    let kind: Kind
    /// mg/dL.
    let value: Double
    let unit: String
    /// The sample this number came from.
    let n: Int
    /// The window the figure was derived over, when that is not obvious.
    let window: DateInterval?
}
