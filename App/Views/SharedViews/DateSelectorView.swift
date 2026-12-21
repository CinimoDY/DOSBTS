//
//  DateSelectorView.swift
//  DOSBTS
//

import SwiftUI

typealias DateSelectorCompletionHandler = (_ value: Date?) -> Void

// MARK: - DateSelectorView

struct DateSelectorView: View {
    // MARK: Lifecycle

    init(key: String, value: Date?, displayValue: String?, completionHandler: DateSelectorCompletionHandler? = nil) {
        self.key = key
        self.value = value
        self.displayValue = displayValue
        self.completionHandler = completionHandler
    }

    // MARK: Internal

    let key: String
    var value: Date?
    var displayValue: String?
    let completionHandler: DateSelectorCompletionHandler?

    var body: some View {
        DOSStepper(
            title: key,
            valueText: displayValue ?? "—",
            onDecrement: { step(by: -30) },
            onIncrement: { step(by: 30) }
        )
    }

    private func step(by minutes: Double) {
        let date = (value ?? Date()).toRounded(on: 15, .minute).addingTimeInterval(minutes * 60)
        completionHandler?(date)
    }
}

// MARK: - DateSelectorView_Previews

struct DateSelectorView_Previews: PreviewProvider {
    static var previews: some View {
        DateSelectorView(key: "Key", value: Date(), displayValue: Date().toLocalTime())
    }
}
