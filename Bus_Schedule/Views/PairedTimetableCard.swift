//
//  PairedTimetableCard.swift
//  Bus_Schedule
//
//  Scrollable paired Phase II <-> Phase I timetable card with Remaining/All
//  filtering and interactive column-header direction switching.
//

import SwiftUI
import UIKit
import BusScheduleCore

struct PairedTimetableCard: View {
    @Binding var location: Location
    let dayType: DayType
    var expandsVertically: Bool = true
    var isPreviewOnly: Bool = false
    let referenceDate: Date

    @State private var showAllRuns: Bool = false

    private var primaryAccent: Color {
        WidgetTheme.accentColor(for: location)
    }

    var body: some View {
        let currentSeconds = Schedule.secondsFromMidnight(for: referenceDate)
        let allRows = Schedule.timetableRows(
            for: location,
            dayType: dayType,
            currentSecondsFromMidnight: currentSeconds
        )
        let remainingCount = Schedule.remainingRunCount(in: allRows, for: location)
        let upcomingRows = allRows.filter { $0.status != .past }
        let isShowingAll = isPreviewOnly || showAllRuns || upcomingRows.isEmpty
        let visibleRows = isShowingAll ? allRows : upcomingRows
        let highlightedID = isPreviewOnly ? nil : allRows.first(where: \.isHighlighted)?.id

        VStack(spacing: 0) {
            cardHeader(
                remainingCount: remainingCount,
                totalCount: allRows.count,
                hasUpcoming: !isPreviewOnly && !upcomingRows.isEmpty,
                isShowingAll: isShowingAll
            )
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 9)

            columnHeaderBar
                .padding(.horizontal, 14)
                .padding(.bottom, 7)

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 0.5)

            ScrollViewReader { scrollProxy in
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 2) {
                        ForEach(visibleRows) { row in
                            timetableRowView(row: row, isFinalRow: row.id == allRows.last?.id)
                                .id(row.id)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
                .frame(
                    maxWidth: .infinity,
                    minHeight: expandsVertically ? 180 : 250,
                    maxHeight: expandsVertically ? .infinity : 290
                )
                .onChange(of: showAllRuns) { _, newValue in
                    let targetID = newValue ? highlightedID : visibleRows.first?.id
                    guard let targetID else { return }
                    withAnimation(.easeInOut(duration: 0.28)) {
                        scrollProxy.scrollTo(targetID, anchor: newValue ? .center : .top)
                    }
                }
                .onChange(of: location) { _, _ in
                    guard isShowingAll, let highlightedID else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        scrollProxy.scrollTo(highlightedID, anchor: .center)
                    }
                }
                .onChange(of: dayType) { _, _ in
                    let targetID = highlightedID ?? visibleRows.first?.id
                    guard let targetID else { return }
                    scrollProxy.scrollTo(targetID, anchor: highlightedID != nil ? .center : .top)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.secondary.opacity(0.08))
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
    }

    private func cardHeader(
        remainingCount: Int,
        totalCount: Int,
        hasUpcoming: Bool,
        isShowingAll: Bool
    ) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Text(BusScheduleStrings.todaysSchedule)
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1.5)
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text("·")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)

                Text(
                    !isShowingAll
                        ? BusScheduleStrings.runsLeft(remainingCount)
                        : BusScheduleStrings.totalRuns(totalCount)
                )
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .minimumScaleFactor(0.8)

            Spacer(minLength: 6)

            if hasUpcoming {
                filterToggle
            }
        }
    }

    private var filterToggle: some View {
        HStack(spacing: 2) {
            filterChip(title: BusScheduleStrings.remaining, isSelected: !showAllRuns) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                    showAllRuns = false
                }
            }

            filterChip(title: BusScheduleStrings.all, isSelected: showAllRuns) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                    showAllRuns = true
                }
            }
        }
        .padding(2)
        .background(
            Capsule()
                .fill(Color.primary.opacity(0.07))
        )
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .lineLimit(1)
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(
                    Group {
                        if isSelected {
                            Capsule()
                                .fill(Color(uiColor: .systemBackground))
                                .shadow(color: Color.black.opacity(0.08), radius: 2, x: 0, y: 1)
                        }
                    }
                )
        }
        .buttonStyle(.plain)
    }

    private var columnHeaderBar: some View {
        HStack(spacing: 0) {
            columnHeaderButton(
                title: BusScheduleStrings.phaseII,
                target: .phIINewCampus,
                dotColor: WidgetTheme.accentColor(for: .phIINewCampus)
            )

            columnHeaderButton(
                title: BusScheduleStrings.phaseI,
                target: .phIParkingLot,
                dotColor: WidgetTheme.accentColor(for: .phIParkingLot)
            )

            Spacer(minLength: 0)
                .frame(width: 66)
        }
    }

    private func columnHeaderButton(title: String, target: Location, dotColor: Color) -> some View {
        let isActive = location == target
        return Button {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                location = target
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(dotColor.opacity(isActive ? 1.0 : 0.45))
                    .frame(width: 6, height: 6)

                Text(title)
                    .font(.system(size: 11.5, weight: isActive ? .bold : .semibold))
                    .foregroundStyle(isActive ? Color.primary : Color.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func timetableRowView(row: TimetableRow, isFinalRow: Bool) -> some View {
        let isHighlighted = !isPreviewOnly && row.isHighlighted
        let isPastRow = !isPreviewOnly && row.status == .past
        let isPhIIPast = !isPreviewOnly && row.isPhIIPast
        let isPhIPast = !isPreviewOnly && row.isPhIPast
        let rowAccent: Color = row.status == .activeLoop ? .green : primaryAccent

        return HStack(spacing: 0) {
            // Phase II Departure Column
            HStack(spacing: 6) {
                Capsule()
                    .fill(isHighlighted ? rowAccent : Color.clear)
                    .frame(width: 3, height: 16)

                Text(row.phIITime ?? "—")
                    .font(.system(
                        size: 15,
                        weight: isHighlighted && location == .phIINewCampus ? .bold : .medium,
                        design: .rounded
                    ))
                    .monospacedDigit()
                    .foregroundStyle(
                        cellForeground(
                            isPast: isPhIIPast,
                            isPrimaryColumn: location == .phIINewCampus,
                            isHighlighted: isHighlighted
                        )
                    )
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Phase I Departure / Loop Column
            Group {
                if row.isPhIReturnImmediately {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10, weight: .bold))
                        Text(BusScheduleStrings.loop)
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                    }
                    .foregroundStyle(
                        isPhIPast && !isHighlighted
                            ? Color.secondary.opacity(0.55)
                            : Color.green
                    )
                } else {
                    Text(row.phITime ?? "—")
                        .font(.system(
                            size: 15,
                            weight: isHighlighted && location == .phIParkingLot ? .bold : .medium,
                            design: .rounded
                        ))
                        .monospacedDigit()
                        .foregroundStyle(
                            cellForeground(
                                isPast: isPhIPast || row.phITime == nil,
                                isPrimaryColumn: location == .phIParkingLot,
                                isHighlighted: isHighlighted
                            )
                        )
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Trailing Status Badge Slot
            Group {
                if isPreviewOnly {
                    if isFinalRow {
                        statusPill(text: BusScheduleStrings.lastUpper, color: .orange)
                    } else {
                        Color.clear
                    }
                } else {
                    switch row.status {
                    case .nextPrimary where isFinalRow:
                        statusPill(text: BusScheduleStrings.lastUpper, color: .orange)
                    case .nextPrimary:
                        statusPill(text: BusScheduleStrings.next, color: primaryAccent)
                    case .activeLoop:
                        statusPill(text: BusScheduleStrings.loopActive, color: .green)
                    case .upcoming where isFinalRow:
                        statusPill(text: BusScheduleStrings.lastUpper, color: .orange)
                    default:
                        Color.clear
                    }
                }
            }
            .frame(width: 66, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6.5)
        .background(
            Group {
                if isHighlighted {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(rowAccent.opacity(0.12))
                }
            }
        )
        .opacity(isPastRow ? 0.46 : 1.0)
    }

    private func cellForeground(
        isPast: Bool,
        isPrimaryColumn: Bool,
        isHighlighted: Bool
    ) -> Color {
        if isHighlighted && isPrimaryColumn {
            return .primary
        }
        if isPast {
            return .secondary.opacity(0.65)
        }
        return isPrimaryColumn ? .primary : .secondary
    }

    private func statusPill(text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(color.opacity(0.15))
            )
    }
}
