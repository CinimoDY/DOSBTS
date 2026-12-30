//
//  ChartLabOverlay.swift
//  DOSBTS
//
//  Chart Lab (DMNC-1500) overlay seam: one case per mark-set, one arm each in
//  `LabOverlayMarks.marks(for:)`.
//

/// One additive mark-set a lab tab switches on inside `LabChartView`.
enum ChartLabOverlay: Hashable, CaseIterable {
    case nightContext          // P1 (sleep stages, HR, cross-midnight ribbon)

    /// Stable draw order (declaration order), so the mark tree a tab builds is
    /// deterministic no matter how the `Set` happens to iterate.
    var drawOrder: Int {
        ChartLabOverlay.allCases.firstIndex(of: self) ?? 0
    }
}
