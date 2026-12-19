//
//  AddInsulinIntent.swift
//  DOSBTSApp
//
//  "Hey Siri, log 2 units of insulin" / "log 3 units of basal".
//
//  Stored through `SiriLogging`, so Siri only confirms a dose that is really stored.
//

import AppIntents
import Foundation

struct AddInsulinIntent: AppIntent {
    static let title: LocalizedStringResource = "Log insulin"

    static let description = IntentDescription(
        "Log an insulin dose into DOSBTS — meal, snack, correction, or basal.",
        categoryName: "Logging"
    )

    @Parameter(title: "Units", controlStyle: .field, inclusiveRange: (0.05, 50))
    var units: Double

    @Parameter(
        title: "Type",
        description: "Defaults to snack bolus when omitted (rapid-acting, no meal anchor).",
        default: .snack
    )
    var type: InsulinTypeAppEnum

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$units) units of \(\.$type)")
    }

    /// The intent doesn't need to open the app — it writes and confirms via
    /// voice/text. Setting `openAppWhenRun = false` lets Siri run it in the
    /// background.
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date()
        let resolvedType = type.insulinType
        // Bolus deliveries are zero-duration (ends == starts). Basal entries
        // get a 24h duration to match the in-app default for once-daily
        // injections (Tresiba/Lantus/Levemir). Users editing the timing
        // manually do it from the Add Insulin screen — Siri is the fast path.
        let ends = resolvedType == .basal
            ? Calendar.current.date(byAdding: .hour, value: 24, to: now) ?? now.addingTimeInterval(24 * 60 * 60)
            : now
        let delivery = InsulinDelivery(starts: now, ends: ends, units: units, type: resolvedType)

        try await SiriLogging.log(delivery)

        let typeLabel = InsulinTypeAppEnum.caseDisplayRepresentations[type]?.title ?? "insulin"
        return .result(dialog: "Logged \(SpokenStatus.units(units)) of \(typeLabel).")
    }
}
