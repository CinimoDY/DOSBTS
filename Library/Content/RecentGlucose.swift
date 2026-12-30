//
//  RecentGlucose.swift
//  DOSBTS
//

import Foundation

// MARK: - RecentGlucose

/// The live readings of the last hours, kept by the reducer.
///
/// `sensorGlucoseValues` is for the screen: it is not reloaded in the background and
/// holds another day while you look at one. Anything that must be right with the phone
/// locked (alarm slope, snooze, widget line) reads this list instead.
enum RecentGlucose {
    static let window: TimeInterval = 6 * 60 * 60

    /// No line is drawn across a longer break: nobody knows what glucose did there.
    /// A transmitter that reads every 15 minutes may miss one reading.
    static let maxDrawnGap: TimeInterval = 35 * 60

    /// The readings after the last such break, for a line that can't show one.
    static func sinceLastGap(_ readings: [SensorGlucose]) -> [SensorGlucose] {
        guard let start = readings.indices.dropFirst().last(where: {
            readings[$0].timestamp.timeIntervalSince(readings[$0 - 1].timestamp) > maxDrawnGap
        }) else { return readings }
        return Array(readings[start...])
    }

    /// Adds new live readings.
    static func adding(_ new: [SensorGlucose], to existing: [SensorGlucose], now: Date) -> [SensorGlucose] {
        let newIDs = Set(new.map(\.id))
        return trimmed(existing.filter { !newIDs.contains($0.id) } + new, now: now)
    }

    /// Takes over what was loaded from the database. Live readings newer than the load
    /// stay, since it may have started before they were stored; a load of an older day
    /// falls outside the window and changes nothing.
    static func merging(loaded: [SensorGlucose], into existing: [SensorGlucose], now: Date) -> [SensorGlucose] {
        let loaded = trimmed(loaded, now: now)
        guard let newestLoaded = loaded.last else { return trimmed(existing, now: now) }
        return loaded + trimmed(existing, now: now).filter { $0.timestamp > newestLoaded.timestamp }
    }

    private static func trimmed(_ readings: [SensorGlucose], now: Date) -> [SensorGlucose] {
        let start = now.addingTimeInterval(-window)
        return readings.filter { $0.timestamp >= start }.sorted { $0.timestamp < $1.timestamp }
    }
}
