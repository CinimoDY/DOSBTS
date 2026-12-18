//
//  EventMarkerLaneView.swift
//  DOSBTS
//
//  Flag-and-chip marker rendering per the locked Q2 final-lock design
//  (.superpowers/brainstorm/35252-1777068283/content/q2-marker-overlap-v15-final-lock.html).
//

import SwiftUI

/// Insulin and exercise chips. Meals are drawn under the curve instead
/// (`CarbBarLaneView`, DMNC-1783).
struct EventMarkerLaneView: View {
    let markerGroups: [ConsolidatedMarkerGroup]
    let axis: ChartTimeAxis
    let onTapGroup: (ConsolidatedMarkerGroup) -> Void

    private let laneHeight = ChartLaneBudget.chipLane
    private let edgeTargetHeight: CGFloat = 28
    private let touchTargetWidth: CGFloat = 88
    private let touchTargetHeight: CGFloat = 48
    private let minChipGap: CGFloat = 4

    var body: some View {
        // Pixel-overlap is the SINGLE consolidation authority (DMNC-1415):
        // the axis scales with zoom (via its width), and the chip
        // footprint is content-aware, so chips split when zoomed in and merge
        // only when they'd visually collide. The pure walk lives on the model.
        let split = ConsolidatedMarkerGroup.splitByRange(
            markerGroups, width: axis.plotWidth, xFor: axis.x(for:)
        )
        let consolidated = ConsolidatedMarkerGroup.consolidateByOverlap(
            split.visible,
            xFor: axis.x(for:),
            estimatedWidth: { $0.estimatedChipWidth(isScored: false) },
            minGap: minChipGap
        )
        let (earlier, remaining) = ConsolidatedMarkerGroup.foldIntoEdge(
            split.earlier, .earlier, visible: consolidated, width: axis.plotWidth, xFor: axis.x(for:), minGap: minChipGap
        )
        let (later, visualGroups) = ConsolidatedMarkerGroup.foldIntoEdge(
            split.later, .later, visible: remaining, width: axis.plotWidth, xFor: axis.x(for:), minGap: minChipGap
        )

        ZStack(alignment: .bottom) {
            ForEach(visualGroups, id: \.id) { group in
                FlagView(group: group)
                .frame(width: touchTargetWidth, height: touchTargetHeight, alignment: .bottom)
                .contentShape(Rectangle())
                .onTapGesture { onTapGroup(group) }
                .position(x: axis.x(for: group.time), y: laneHeight - touchTargetHeight / 2 - 2)
                .accessibilityLabel(accessibilityLabel(for: group))
                .accessibilityAddTraits(.isButton)
            }
        }
        .frame(height: laneHeight)
        // Above the other chips: these have no place on the curve.
        .overlay(alignment: .topLeading) { if let earlier { edgeChip(earlier) } }
        .overlay(alignment: .topTrailing) { if let later { edgeChip(later) } }
        .padding(.trailing, ChartTimeAxis.yAxisPadding)
        .clipped()
    }

    private func edgeChip(_ edge: ChartEdgeGroup) -> some View {
        FlagView(group: edge.group, edgeLabel: edge.label)
            .fixedSize()
            .frame(minHeight: edgeTargetHeight, alignment: .top)
            .contentShape(Rectangle())
            .onTapGesture { onTapGroup(edge.group) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(accessibilityLabel(for: edge.group)), \(edge.includesVisible ? "some " : "")\(edge.edge.rawValue) than the glucose curve")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onTapGroup(edge.group) }
    }

    private func accessibilityLabel(for group: ConsolidatedMarkerGroup) -> String {
        if group.isSingle, let m = group.markers.first {
            switch m.type {
            case .meal: return "Meal at \(m.time.toLocalTime())"
            case .bolus: return "Bolus at \(m.time.toLocalTime())"
            case .correction: return "Correction bolus at \(m.time.toLocalTime())"
            case .basal: return "Basal at \(m.time.toLocalTime())"
            case .exercise: return "Exercise at \(m.time.toLocalTime())"
            }
        }
        return "\(group.markers.count) entries at \(group.time.toLocalTime())"
    }
}

// MARK: - FlagView

/// Small black chip with amber-dim border and a 22pt vertical pole anchored at
/// the chip's bottom-centre. Each chip has 1–3 stacked rows in the locked order
/// insulin → meal → exercise; all insulin sub-types share the single insulin
/// row (see `ConsolidatedMarkerGroup.chipRows(isScored:)`) so the chip never
/// overflows the 60pt lane.
private struct FlagView: View {
    let group: ConsolidatedMarkerGroup
    var edgeLabel: String?

    var body: some View {
        chip
    }

    private var chip: some View {
        let rows = group.chipRows(isScored: false)
        return VStack(alignment: .leading, spacing: 1) {
            if let edgeLabel {
                Text(edgeLabel)
                    .font(DOSTypography.micro)
                    .foregroundStyle(AmberTheme.amberSoft)
            }
            ForEach(rows.indices, id: \.self) { idx in
                let row = rows[idx]
                HStack(spacing: 4) {
                    iconView(for: row.leadType)
                        .foregroundStyle(row.leadType.color)
                    ForEach(row.segments.indices, id: \.self) { segIdx in
                        let seg = row.segments[segIdx]
                        Text(seg.label)
                            .font(DOSTypography.mono(size: 11, weight: .semibold))
                            .foregroundStyle(seg.type.color)
                    }
                }
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(AmberTheme.dosBlack.opacity(0.92))
        .overlay(
            Rectangle()
                .stroke(AmberTheme.amberDark, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func iconView(for type: EventMarkerType) -> some View {
        switch type {
        case .meal:
            AppleIcon().frame(width: 11, height: 11)
        case .bolus:
            Image(systemName: "syringe.fill").font(DOSTypography.mono(size: 11))
        case .correction:
            Image(systemName: "syringe.fill").font(DOSTypography.mono(size: 11))
        case .basal:
            Image(systemName: "syringe").font(DOSTypography.mono(size: 11))
        case .exercise:
            Image(systemName: "figure.run").font(DOSTypography.mono(size: 11))
        }
    }
}
