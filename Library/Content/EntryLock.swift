//
//  EntryLock.swift
//  DOSBTS
//
//  A logged meal or dose can be corrected for 48 hours, counted from its own time.
//  After that it can only be deleted.
//

import Foundation

enum EntryLock {
    static let hours = 48

    static func isLocked(_ entryTime: Date, now: Date = Date()) -> Bool {
        entryTime < oldestTime(now: now)
    }

    /// The times an entry can be moved to: the last 48 hours, never the future. One that
    /// already lies ahead (a planned dose) may stay where it is.
    static func allowedTimes(for entryTime: Date, now: Date = Date()) -> ClosedRange<Date> {
        oldestTime(now: now) ... max(now, entryTime)
    }

    /// Entries are stored by the minute.
    private static func oldestTime(now: Date) -> Date {
        let oldest = now.addingTimeInterval(-Double(hours) * 60 * 60)
        return Date(timeIntervalSinceReferenceDate: (oldest.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }
}
