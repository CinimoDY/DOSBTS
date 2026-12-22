//
//  AddInsulinIntent.swift
//  DOSBTSApp
//
//  "Log insulin" and "Log a late dose". Siri asks for whatever wasn't said, reads the
//  dose back and stores it only after a yes.
//

import AppIntents
import Foundation

struct AddInsulinIntent: AppIntent {
    static let title: LocalizedStringResource = "Log insulin"
    static let description = IntentDescription("Logs an insulin dose you have just taken. Asks before saving.", categoryName: "Logging")
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Units", controlStyle: .field, inclusiveRange: (0.05, 50), requestValueDialog: "How many units?")
    var units: Double

    // No default: a basal dose saved as a bolus would count as that much rapid insulin on board.
    @Parameter(title: "Type", requestValueDialog: "Which type of insulin?")
    var type: InsulinTypeAppEnum

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$units) units of \(\.$type)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let summary = "\(SpokenStatus.units(units)) of \(type.spokenName)"

        try await requestConfirmation(actionName: .log, dialog: "Log \(summary)?")
        try await SiriLogging.log(.logged(units: units, type: type.insulinType, at: Date()))

        return .result(dialog: "Logged \(summary).")
    }
}

/// An intent of its own, because Siri only asks for a time that is required.
struct LogLateInsulinIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a late dose"
    static let description = IntentDescription("Logs an insulin dose you took earlier, up to 48 hours ago. Asks before saving.", categoryName: "Logging")
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Units", controlStyle: .field, inclusiveRange: (0.05, 50), requestValueDialog: "How many units?")
    var units: Double

    @Parameter(title: "Type", requestValueDialog: "Which type of insulin?")
    var type: InsulinTypeAppEnum

    @Parameter(title: "Taken at", kind: .dateTime, requestValueDialog: "When did you take it?")
    var takenAt: Date

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$units) units of \(\.$type) taken at \(\.$takenAt)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date()
        // "Eight" can be understood as the eight o'clock still to come.
        guard takenAt <= now else {
            throw $takenAt.needsValueError("That is still ahead. When did you take it? Say today or yesterday, and the time.")
        }
        guard !EntryLock.isLocked(takenAt, now: now) else {
            throw $takenAt.needsValueError("That is more than \(EntryLock.hours) hours ago. When did you take it?")
        }

        let summary = "\(SpokenStatus.units(units)) of \(type.spokenName), taken \(SpokenStatus.time(takenAt, now: now))"

        try await requestConfirmation(actionName: .log, dialog: "Log \(summary)?")
        try await SiriLogging.log(.logged(units: units, type: type.insulinType, at: takenAt))

        return .result(dialog: "Logged \(summary).")
    }
}

extension InsulinDelivery {
    /// A dose logged by voice. Basal lasts 24 hours, as on the insulin screen.
    static func logged(units: Double, type: InsulinType, at time: Date) -> InsulinDelivery {
        let ends = type == .basal ? time.addingTimeInterval(24 * 60 * 60) : time
        return InsulinDelivery(starts: time, ends: ends, units: units, type: type)
    }
}
