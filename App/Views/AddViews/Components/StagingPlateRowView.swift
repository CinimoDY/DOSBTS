//
//  StagingPlateRowView.swift
//  DOSBTS
//

import SwiftUI

enum StagingPlateRowLogic {
    static func applyAmountChange(item: inout EditableFoodItem, newAmount: Double) {
        let clamped = min(max(newAmount, 0), 10000)
        item.currentAmountG = clamped
        if let ratio = item.carbsPerG {
            item.carbsG = ratio * clamped
        }
    }

    /// `ratioBeforeEdit` is the carbs per gram when typing began: the link to the amount
    /// comes back once the same carbs are typed again.
    static func applyCarbsChange(item: inout EditableFoodItem, newCarbs: Double, ratioBeforeEdit: Double? = nil) {
        item.carbsG = newCarbs
        if let ratio = ratioBeforeEdit ?? item.carbsPerG, let amt = item.currentAmountG {
            item.carbsPerG = abs(newCarbs - ratio * amt) > 0.5 ? nil : ratio
        }
    }

    static func summary(for item: EditableFoodItem) -> String {
        if let amt = item.currentAmountG {
            return "\(Int(amt.rounded()))g · \(Int(item.carbsG.rounded()))g C"
        }
        return "\(Int(item.carbsG.rounded()))g C"
    }
}

struct StagingPlateRowView: View {
    @Binding var item: EditableFoodItem
    var onBarcodeRescan: (UUID) -> Void = { _ in }
    /// Opens/closes the inline REPLACE panel (history search + speech) for this
    /// row. The plate hosts the panel; the row only owns the trigger (DMNC-1561).
    var onReplace: (UUID) -> Void = { _ in }
    var isReplacing: Bool = false
    var isExpanded: Bool
    var onToggleExpand: () -> Void

    @FocusState private var isNameFocused: Bool
    @FocusState private var isCarbsFocused: Bool
    @State private var ratioBeforeCarbsEdit: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            collapsedHeader
            if isExpanded { expandedFields }
        }
    }

    private var collapsedHeader: some View {
        HStack {
            Text(item.name.isEmpty ? "New item" : item.name)
                .font(DOSTypography.body)
                .foregroundStyle(item.name.isEmpty ? AmberTheme.amberSoft : AmberTheme.amber)
            Spacer()
            Text(StagingPlateRowLogic.summary(for: item))
                .font(DOSTypography.caption)
                .foregroundStyle(AmberTheme.amber)
            Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                .font(DOSTypography.caption)
                .foregroundStyle(AmberTheme.amberDark)
        }
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(AnimationTokens.easeStandard) { onToggleExpand() } }
    }

    @ViewBuilder
    private var expandedFields: some View {
        VStack(spacing: DOSSpacing.sm) {
            HStack {
                Text("Name").font(DOSTypography.caption).foregroundStyle(AmberTheme.amber)
                TextField("Food name", text: $item.name)
                    .multilineTextAlignment(.trailing)
                    .focused($isNameFocused)
                Button { onReplace(item.id) } label: {
                    Image(systemName: "magnifyingglass")
                        .font(DOSTypography.mono(size: 18))
                        .frame(width: 44, height: 44)
                        .foregroundStyle(isReplacing ? AmberTheme.amber : AmberTheme.amberDark)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Replace item")
                .accessibilityHint("Search your food history or say a food")
                Button { onBarcodeRescan(item.id) } label: {
                    Image(systemName: "barcode.viewfinder")
                        .font(DOSTypography.mono(size: 18))
                        .frame(width: 44, height: 44)
                        .foregroundStyle(AmberTheme.amberDark)
                }
                .buttonStyle(.plain)
            }
            if item.currentAmountG != nil {
                HStack {
                    Text("Amount").font(DOSTypography.caption).foregroundStyle(AmberTheme.amber)
                    // Emptied counts as 0, not as no amount, which would remove this row.
                    DecimalField(placeholder: "0", value: $item.currentAmountG, emptyValue: 0)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                        .onChange(of: item.currentAmountG) { _, new in
                            guard let new else { return }
                            StagingPlateRowLogic.applyAmountChange(item: &item, newAmount: new)
                        }
                    Text("g").font(DOSTypography.caption).foregroundStyle(AmberTheme.amber)
                }
            }
            HStack {
                Text("Carbs").font(DOSTypography.caption).foregroundStyle(AmberTheme.amber)
                DecimalField(value: $item.carbsG)
                    .focused($isCarbsFocused)
                    .onChange(of: isCarbsFocused) { _, focused in
                        ratioBeforeCarbsEdit = focused ? item.carbsPerG : nil
                    }
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
                    .onChange(of: item.carbsG) { _, new in
                        StagingPlateRowLogic.applyCarbsChange(item: &item, newCarbs: new, ratioBeforeEdit: ratioBeforeCarbsEdit)
                    }
                Text("g").font(DOSTypography.caption).foregroundStyle(AmberTheme.amber)
                if item.carbsPerG == nil && item.currentAmountG != nil {
                    Text("manual")
                        .font(DOSTypography.caption)
                        .foregroundStyle(AmberTheme.amber)
                }
            }
        }
        .padding(.leading, DOSSpacing.md)
    }
}
