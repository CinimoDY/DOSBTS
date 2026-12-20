//
//  StatTerm.swift
//  DOSBTS
//
//  What the abbreviations on the statistics cards mean (DMNC-1855).
//

import Foundation

enum StatTerm: String, CaseIterable, Identifiable {
    case gmi = "GMI"
    case tir = "TIR"
    case sd = "SD"
    case cv = "CV"

    /// Up to this CV a card says "Stable".
    static let stableCV: Double = 33

    var id: String { rawValue }

    var name: String {
        switch self {
        case .gmi: return "Glucose Management Indicator"
        case .tir: return "Time in Range"
        case .sd: return "Standard Deviation"
        case .cv: return "Coefficient of Variation"
        }
    }

    func explanation(low: Int, high: Int, glucoseUnit: GlucoseUnit) -> String {
        switch self {
        case .gmi:
            return "An estimate of your HbA1c (A1C), worked out from your average glucose."
        case .tir:
            let range = "\(low.asGlucose(glucoseUnit: glucoseUnit))–\(high.asGlucose(glucoseUnit: glucoseUnit, withUnit: true))"
            return "How much of the time your glucose was within your limits, \(range). From 70% the card says \"On target\"."
        case .sd:
            return "How far your readings usually are from your average. Lower means steadier."
        case .cv:
            return "The SD as a share of your average, so you can compare periods with different averages. Lower means steadier. Up to \(Int(Self.stableCV))% the card says \"Stable\"."
        }
    }
}
