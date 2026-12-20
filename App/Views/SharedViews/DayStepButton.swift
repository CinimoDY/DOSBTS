//
//  DayStepButton.swift
//  DOSBTS
//

import SwiftUI

/// "<" or ">": moves the chart and the Log one day. It keeps its place when there is
/// no such day, so nothing beside it moves.
struct DayStepButton: View {
    enum Direction {
        case back, forward
    }

    @EnvironmentObject var store: DirectStore
    let direction: Direction

    var body: some View {
        Button {
            let day = store.state.selectedDate ?? Date()
            store.dispatch(.setSelectedDate(selectedDate: Calendar.current.date(byAdding: .day, value: direction == .back ? -1 : 1, to: day)))
            DirectNotifications.shared.hapticFeedback()
        } label: {
            Text(verbatim: direction == .back ? "<" : ">")
                .font(DOSTypography.mono(size: 17, weight: .bold))
                .foregroundStyle(AmberTheme.amberSoft)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .accessibilityLabel(direction == .back ? "Previous day" : "Next day")
        }
        .buttonStyle(.plain)
        .opacity(isAvailable ? 1 : 0)
        .disabled(!isAvailable)
    }

    private var isAvailable: Bool {
        switch direction {
        case .back: return (store.state.selectedDate ?? Date()).startOfDay > store.state.minSelectedDate.startOfDay
        case .forward: return store.state.selectedDate != nil
        }
    }
}
