//
//  FoodWeekView.swift
//  DOSBTSApp
//

import SwiftUI

/// The Digest's week grid: 7 days by time of day, square size = carbs.
struct FoodWeekView: View {
    let week: FoodWeek

    private struct Selection: Equatable {
        let day: Date
        let slot: FoodWeek.Slot
    }

    @State private var selection: Selection?

    private static let cellSide: CGFloat = 36

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = format
        return formatter
    }

    private static let weekday = formatter("EEEEEE")
    private static let dayLabel = formatter("EEE MMM d")
    private static let time = formatter("HH:mm")

    var body: some View {
        VStack(alignment: .leading, spacing: DOSSpacing.sm) {
            if week.isEmpty {
                Text("NO MEALS IN THESE 7 DAYS")
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amber)
            } else {
                grid
                VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
                    Text("Square size = carbs in that slot.")
                    if hasUnloggedCell {
                        Text("? = carbs not logged.")
                    }
                    if selection == nil {
                        Text("Tap a square for its meals.")
                    }
                }
                .font(DOSTypography.caption)
                .foregroundStyle(AmberTheme.amberSoft)
                detail
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Grid

    private var grid: some View {
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                Color.clear
                    .gridCellUnsizedAxes([.horizontal, .vertical])
                ForEach(week.days) { day in
                    Text(verbatim: Self.weekday.string(from: day.date).uppercased())
                        .font(DOSTypography.label)
                        .foregroundStyle(AmberTheme.amberSoft)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(week.slots.indices, id: \.self) { index in
                GridRow {
                    Text(verbatim: week.slots[index].label)
                        .font(DOSTypography.label)
                        .foregroundStyle(AmberTheme.amberSoft)
                        .fixedSize()
                        .padding(.trailing, DOSSpacing.xs)
                    ForEach(week.days) { day in
                        cellButton(day.cells[index], on: day.date)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityChildren {
            ForEach(week.days) { day in
                Text(verbatim: FoodWeek.summary(of: day))
            }
        }
    }

    private func cellButton(_ cell: FoodWeek.Cell, on date: Date) -> some View {
        let target = Selection(day: date, slot: cell.slot)
        return Button {
            selection = selection == target ? nil : target
        } label: {
            ZStack {
                Rectangle()
                    .fill(AmberTheme.cardBackground)
                if cell.carbs != nil {
                    let side = Self.cellSide * week.sideFraction(cell)
                    Rectangle()
                        .fill(AmberTheme.amber)
                        .frame(width: side, height: side)
                }
                if selection == target {
                    Rectangle()
                        .stroke(AmberTheme.amberLight, lineWidth: 2)
                }
            }
            .frame(width: Self.cellSide, height: Self.cellSide)
            .overlay(alignment: .topTrailing) {
                if cell.hasUnloggedCarbs {
                    Text(verbatim: "?")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                        .frame(width: 14, height: 14)
                        .background(AmberTheme.dosBlack)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Not `.disabled`: that dims the empty cells.
        .allowsHitTesting(!cell.meals.isEmpty)
    }

    private var hasUnloggedCell: Bool {
        week.days.contains { $0.cells.contains(where: \.hasUnloggedCarbs) }
    }

    // MARK: Tapped square

    @ViewBuilder
    private var detail: some View {
        if let selection,
           let cell = week.days.first(where: { $0.date == selection.day })?.cells.first(where: { $0.slot == selection.slot }),
           !cell.meals.isEmpty {
            VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
                Text(verbatim: "\(Self.dayLabel.string(from: selection.day)) \(selection.slot.label) · \(FoodDay.carbsLabel(cell.meals) ?? "NOT LOGGED")")
                    .dosHeader()
                ForEach(cell.meals) { meal in
                    HStack(alignment: .firstTextBaseline, spacing: DOSSpacing.sm) {
                        Text(Self.time.string(from: meal.timestamp))
                        Text(verbatim: meal.mealDescription.isEmpty ? "Meal" : meal.mealDescription)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        Text(verbatim: meal.carbsGrams.map { "\(Int($0.rounded()))g" } ?? "NOT LOGGED")
                            .fixedSize()
                    }
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amber)
                }
            }
        }
    }
}
