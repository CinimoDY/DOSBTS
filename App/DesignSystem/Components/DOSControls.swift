//
//  DOSControls.swift
//  DOSBTS
//
//  The switch, date field and slider in DOS terms: square, amber, monospaced.
//  Apple's own controls stay underneath where they do the work (the date
//  wheel), so VoiceOver and large text keep working.
//

import SwiftUI

// MARK: - Switch

/// A square switch: the block sits right and lights when on.
struct DOSToggleStyle: ToggleStyle {
    var tint: Color = AmberTheme.amber

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(AnimationTokens.snappy) { configuration.isOn.toggle() }
        } label: {
            HStack(spacing: DOSSpacing.sm) {
                configuration.label
                    .frame(maxWidth: .infinity, alignment: .leading)
                track(isOn: configuration.isOn)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }

    private func track(isOn: Bool) -> some View {
        let color = isEnabled ? (isOn ? tint : AmberTheme.amberDark) : AmberTheme.borderStrong
        return Rectangle()
            .fill(isOn ? color.opacity(0.15) : Color.clear)
            .frame(width: 44, height: 24)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Rectangle()
                    .fill(color)
                    .frame(width: 18, height: 18)
                    .padding(3)
            }
            .overlay(Rectangle().stroke(color, lineWidth: 1))
    }
}

extension ToggleStyle where Self == DOSToggleStyle {
    static var dos: DOSToggleStyle { DOSToggleStyle() }
}

// MARK: - Date field

/// The value in a box; tapping it opens the wheel below, in place, never in a
/// popover (which on iPhone would be a sheet inside a sheet).
struct DOSDateField: View {
    let title: String
    @Binding var selection: Date
    var range: ClosedRange<Date>? = nil
    var components: DatePickerComponents = [.date, .hourAndMinute]

    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: DOSSpacing.xs) {
            Button {
                withAnimation(AnimationTokens.snappy) { isOpen.toggle() }
            } label: {
                HStack(spacing: DOSSpacing.sm) {
                    if !title.isEmpty {
                        Text(title)
                            .font(DOSTypography.body)
                            .foregroundStyle(AmberTheme.amber)
                    }
                    Spacer(minLength: DOSSpacing.sm)
                    Text(verbatim: Self.valueText(selection, components: components))
                        .font(DOSTypography.mono(size: 15, weight: .semibold))
                        .foregroundStyle(isOpen ? AmberTheme.inkOnAmber : AmberTheme.amber)
                        .padding(.horizontal, DOSSpacing.sm)
                        .padding(.vertical, DOSSpacing.xxs)
                        .background(isOpen ? AmberTheme.amber : Color.clear)
                        .overlay(Rectangle().stroke(AmberTheme.amberDark, lineWidth: 1))
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title.isEmpty ? "Time" : title)
            .accessibilityValue(Self.valueText(selection, components: components))
            .accessibilityHint(isOpen ? "Closes the picker" : "Opens a picker")

            if isOpen {
                wheel
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private var wheel: some View {
        if let range {
            DatePicker(title, selection: $selection, in: range, displayedComponents: components)
        } else {
            DatePicker(title, selection: $selection, displayedComponents: components)
        }
    }

    /// "01:28", "TODAY 01:28", "YESTERDAY 23:10" or "19 DEC 08:00".
    static func valueText(_ date: Date, components: DatePickerComponents, calendar: Calendar = .current) -> String {
        let time = date.toLocalTime()
        guard components.contains(.date) else { return time }
        let day: String
        if calendar.isDateInToday(date) {
            day = "TODAY"
        } else if calendar.isDateInYesterday(date) {
            day = "YESTERDAY"
        } else {
            day = date.formatted(.dateTime.day().month(.abbreviated)).uppercased()
        }
        return components.contains(.hourAndMinute) ? "\(day) \(time)" : day
    }
}

// MARK: - Slider

/// A bar of blocks: drag sideways to move the value from where it is. A tap or an
/// up-and-down swipe changes nothing: this sets alarm limits, and it sits in lists
/// that scroll. VoiceOver swipes up and down by one step.
struct DOSSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 0 ... 1
    var step: Double = 0.05
    var label: String = ""
    var valueText: String? = nil

    private let blocks = 20

    /// The value and direction a drag began with; nil between drags.
    @State private var drag: (startValue: Double, isSideways: Bool)?
    /// Resets when the list takes over the touch too, where `onEnded` is never called.
    @GestureState private var isDragging = false

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 2) {
                ForEach(0 ..< blocks, id: \.self) { index in
                    Rectangle()
                        .fill(Double(index) < fraction * Double(blocks) - 0.001 ? AmberTheme.amber : AmberTheme.borderSubtle)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 10)
                    .updating($isDragging) { _, isDragging, _ in isDragging = true }
                    .onChanged { gesture in
                        let current = drag ?? (value, abs(gesture.translation.width) > abs(gesture.translation.height))
                        drag = current
                        guard current.isSideways else { return }

                        let newValue = Self.value(
                            from: current.startValue,
                            movedBy: gesture.translation.width / max(geometry.size.width, 1),
                            range: range,
                            step: step
                        )
                        if newValue != value { value = newValue }
                    }
            )
            .onChange(of: isDragging) { _, isDragging in
                if !isDragging { drag = nil }
            }
        }
        .frame(height: 20)
        .padding(.vertical, DOSSpacing.xs)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(valueText ?? "\(Int((fraction * 100).rounded())) percent")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(value + step, range.upperBound)
            case .decrement: value = max(value - step, range.lowerBound)
            @unknown default: break
            }
        }
    }

    private var fraction: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return (value - range.lowerBound) / span
    }

    /// `fraction`: how far the finger moved, as a part of the bar's width.
    static func value(from start: Double, movedBy fraction: Double, range: ClosedRange<Double>, step: Double) -> Double {
        let raw = start + fraction * (range.upperBound - range.lowerBound)
        let stepped = (raw / step).rounded() * step
        return min(max(stepped, range.lowerBound), range.upperBound)
    }
}

extension Binding where Value == Float {
    /// For the alarm volumes, which are stored as Float.
    var asDouble: Binding<Double> {
        Binding<Double>(get: { Double(wrappedValue) }, set: { wrappedValue = Float($0) })
    }
}

// MARK: - Menu row

/// A settings row whose value opens Apple's menu of choices, with the title and
/// the value in our type. The menu itself stays Apple's: it does the ticks and
/// VoiceOver.
struct DOSMenuRow<Selection: Hashable, Content: View>: View {
    let title: String
    @Binding var selection: Selection
    let valueText: String
    /// One line under the title on what the chosen value does.
    var detail: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        Menu {
            Picker(title, selection: $selection, content: content)
        } label: {
            // The detail runs under the whole row, so a long value can't squeeze it.
            VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
                HStack(spacing: DOSSpacing.sm) {
                    Text(verbatim: title)
                        .font(DOSTypography.body)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: valueText)
                        .font(DOSTypography.mono(size: 15, weight: .semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amberSoft)
                }
                if let detail {
                    Text(verbatim: detail)
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amberSoft)
                        .multilineTextAlignment(.leading)
                }
            }
            .foregroundStyle(AmberTheme.amber)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityValue(valueText)
        .accessibilityHint(detail ?? "")
    }
}

// MARK: - Setting label

/// A setting's name with one line under it saying what it does, as a
/// toggle's label.
struct DOSSettingLabel: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: DOSSpacing.xxs) {
            Text(verbatim: title)
                .font(DOSTypography.body)
            if let detail {
                Text(verbatim: detail)
                    .font(DOSTypography.caption)
                    .foregroundStyle(AmberTheme.amberSoft)
            }
        }
        .multilineTextAlignment(.leading)
    }
}

// MARK: - Stepper

/// − value + in square boxes, for values that move in fixed steps. VoiceOver
/// swipes up and down to change it.
struct DOSStepper: View {
    let title: String
    let valueText: String
    let onDecrement: () -> Void
    let onIncrement: () -> Void

    var body: some View {
        HStack(spacing: DOSSpacing.sm) {
            Text(verbatim: title)
                .font(DOSTypography.body)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                box("minus", action: onDecrement)
                Text(verbatim: valueText)
                    .font(DOSTypography.mono(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, DOSSpacing.sm)
                    .frame(minHeight: 36)
                    .overlay(Rectangle().stroke(AmberTheme.amberDark, lineWidth: 1))
                box("plus", action: onIncrement)
            }
        }
        .foregroundStyle(AmberTheme.amber)
        .frame(minHeight: 44)
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(valueText)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onIncrement()
            case .decrement: onDecrement()
            @unknown default: break
            }
        }
    }

    private func box(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(DOSTypography.bodySmall)
                .frame(width: 44, height: 36)
                .overlay(Rectangle().stroke(AmberTheme.amberDark, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
    }
}
