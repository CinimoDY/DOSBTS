//
//  GlucoseStaleness.swift
//  DOSBTS
//
//  Shared staleness presentation logic (KTD-4): the Overview hero and the
//  persistent status bar must never disagree on stale salience, so the
//  thresholds and tiering live here, not in either view.
//

import Foundation

public enum GlucoseStaleness: Equatable {
    /// Reading is recent enough to act on without a warning.
    case fresh
    /// 5–14 minutes old — yellow warning treatment (`AmberTheme.cgaYellow`).
    case stale(minutes: Int)
    /// 15+ minutes old — red treatment. Dosing on this is dangerous.
    case veryStale(minutes: Int)

    /// Warning appears at 5 minutes.
    public static let staleThresholdMinutes = 5
    /// Warning escalates to red at 15 minutes.
    public static let veryStaleThresholdMinutes = 15

    public static func of(readingTimestamp: Date, now: Date = Date()) -> GlucoseStaleness {
        let elapsed = Int(now.timeIntervalSince(readingTimestamp) / 60)
        if elapsed >= veryStaleThresholdMinutes {
            return .veryStale(minutes: elapsed)
        }
        if elapsed >= staleThresholdMinutes {
            return .stale(minutes: elapsed)
        }
        return .fresh
    }

    /// When a Live Activity showing this reading must be redrawn as stale.
    public static func staleDate(readingTimestamp: Date) -> Date {
        readingTimestamp.addingTimeInterval(TimeInterval(staleThresholdMinutes * 60))
    }

    /// A Live Activity is redrawn at its stale date, possibly a moment early, so the
    /// system's `isStale` counts as at least the first tier.
    public static func ofLiveActivity(readingTimestamp: Date, isStale: Bool, now: Date = Date()) -> GlucoseStaleness {
        let staleness = of(readingTimestamp: readingTimestamp, now: now)
        return isStale && staleness == .fresh ? .stale(minutes: staleThresholdMinutes) : staleness
    }

    /// "X MIN AGO", then hours from 2 h and days from 48 h — nil while fresh.
    public var minutesAgoLabel: String? {
        switch self {
        case .fresh:
            return nil
        case .stale(let minutes), .veryStale(let minutes):
            switch minutes {
            case ..<120: return "\(minutes) MIN AGO"
            case ..<(48 * 60): return "\(minutes / 60) HOURS AGO"
            default: return "\(minutes / (24 * 60)) DAYS AGO"
            }
        }
    }
}
