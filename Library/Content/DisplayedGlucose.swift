//
//  DisplayedGlucose.swift
//  DOSBTS
//

import Foundation

// MARK: - DisplayedGlucose

/// The value at the top of every tab: the sensor's, or a finger-prick measured since.
/// For display only. Alarms, insulin and the treatment countdown keep reading `latestSensorGlucose`.
enum DisplayedGlucose: Equatable {
    case sensor(SensorGlucose)
    case manual(BloodGlucose)

    // MARK: Internal

    /// A finger-prick never covers a sensor that is still sending.
    static func of(sensor: SensorGlucose?, manual: BloodGlucose?, now: Date) -> DisplayedGlucose? {
        guard let manual, manual.timestamp <= latestTimestamp(now: now) else {
            return sensor.map(DisplayedGlucose.sensor)
        }
        guard let sensor else { return .manual(manual) }

        let sensorIsSending = GlucoseStaleness.of(readingTimestamp: sensor.timestamp, now: now) == .fresh
        return sensorIsSending || sensor.timestamp >= manual.timestamp ? .sensor(sensor) : .manual(manual)
    }

    /// Timestamps are rounded to the minute, so an entry made now can lie just ahead.
    static func latestTimestamp(now: Date) -> Date {
        now.addingTimeInterval(60)
    }

    var glucoseValue: Int {
        switch self {
        case .sensor(let glucose): return glucose.glucoseValue
        case .manual(let glucose): return glucose.glucoseValue
        }
    }

    var timestamp: Date {
        switch self {
        case .sensor(let glucose): return glucose.timestamp
        case .manual(let glucose): return glucose.timestamp
        }
    }

    var isManual: Bool {
        if case .manual = self { return true }
        return false
    }

    /// The sensor reports this as a word, not as a number.
    var isAboveRange: Bool {
        guard case .sensor(let glucose) = self else { return false }
        return glucose.type == .high
    }

    /// Nil for a finger-prick: one value has no direction.
    var trend: SensorTrend? {
        guard case .sensor(let glucose) = self else { return nil }
        return glucose.trend
    }
}

extension DirectState {
    func displayedGlucose(now: Date = Date()) -> DisplayedGlucose? {
        let showsManual = DirectConfig.bloodGlucoseInput && showBloodGlucoseInput
        return DisplayedGlucose.of(sensor: latestSensorGlucose, manual: showsManual ? latestBloodGlucose : nil, now: now)
    }
}
