//
//  SleepTimeline.swift
//  DOSBTS
//

import Foundation

enum SleepTimeline {
    /// A shorter break is not worth a gap in the line.
    static let maxBreak: TimeInterval = 5 * 60

    /// Time asleep, from all sources together. Time in bed or awake is left out, and time
    /// without data is simply not covered: it doesn't mean awake.
    static func spans(_ samples: [SleepSample]) -> [DateInterval] {
        samples
            .filter { $0.stage.isAsleep && $0.end > $0.start }
            .sorted { $0.start < $1.start }
            .reduce(into: []) { spans, sample in
                if let last = spans.last, sample.start.timeIntervalSince(last.end) <= maxBreak {
                    spans[spans.count - 1] = DateInterval(start: last.start, end: max(last.end, sample.end))
                } else {
                    spans.append(DateInterval(start: sample.start, end: sample.end))
                }
            }
    }
}
