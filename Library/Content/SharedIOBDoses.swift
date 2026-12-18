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
    /// `deliveries` only holds recent doses, so it is also empty once they have run out.
    let hasLoggedInsulin: Bool

    /// Same calculation as the Overview. Nil for someone who never logged insulin.
    func iob(at date: Date) -> Double? {
        guard hasLoggedInsulin || !deliveries.isEmpty else {
            return nil
        }

        return computeIOB(
            deliveries: deliveries,
            bolusModel: bolusInsulinPreset.model,
            basalModel: .basal(diaMinutes: basalDIAMinutes),
            at: date
        ).total
    }
}

extension UserDefaults {
    /// Adds a dose that was stored without an action (Siri) to the shared IOB.
    ///
    /// A load that read the database just before the dose was stored can still arrive
    /// after this, so the dose also goes on a list that `.setIOBDeliveries` merges in
    /// until a load contains it. On the main actor, like the middlewares that write these.
    @MainActor
    func shareDoseStoredOutsideStore(_ delivery: InsulinDelivery) {
        unloadedDoses.append(delivery)

        if sharedIOBDoses?.deliveries.contains(where: { $0.id == delivery.id }) == false {
            sharedIOBDoses?.deliveries.append(delivery)
        }
    }

    /// `loaded` plus the doses it still lacks. Forgets the rest, and those past the longest DIA.
    func mergeUnloadedDoses(into loaded: [InsulinDelivery], now: Date = Date()) -> [InsulinDelivery] {
        unloadedDoses.removeAll { dose in
            loaded.contains { $0.id == dose.id } || now.timeIntervalSince(dose.starts) > 24 * 60 * 60
        }

        return loaded + unloadedDoses
    }
}
