//
//  SharedIOBDoses.swift
//  DOSBTS
//

import Foundation

/// The doses behind the insulin on board, mirrored to the App Group.
///
/// Doses rather than a finished number, because IOB decays: the widget computes
/// it for the moment it draws. A missing value means "not known" and must show
/// nothing, since an IOB that reads too low invites insulin stacking.
struct SharedIOBDoses: Codable, Equatable {
    var deliveries: [InsulinDelivery]
    let bolusInsulinPreset: InsulinPreset
    let basalDIAMinutes: Int

    /// Same calculation as the Overview.
    func iob(at date: Date) -> Double {
        computeIOB(
            deliveries: deliveries,
            bolusModel: bolusInsulinPreset.model,
            basalModel: .basal(diaMinutes: basalDIAMinutes),
            at: date
        ).total
    }
}
