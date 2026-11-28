//
//  TimetableSheetView.swift
//  Bus_Schedule
//
//  Full-day paired timetable sheet for single-column iPhone and compact
//  landscape layouts. Supports browsing Weekday / Saturday / Sun-Holiday
//  schedules locally without mutating Widgets or Apple Watch.
//

import SwiftUI
import BusScheduleCore

struct TimetableSheetView: View {
    @Environment(\.dismiss) private var dismiss

    @Binding var location: Location
    let activeDayType: DayType
    let automaticDayType: DayType
    var initialDayType: DayType
    var referenceDateOverride: Date? = nil

    @State private var browsingDayType: DayType

    init(
        location: Binding<Location>,
        activeDayType: DayType,
        automaticDayType: DayType,
        initialDayType: DayType,
        referenceDateOverride: Date? = nil
    ) {
        _location = location
        self.activeDayType = activeDayType
        self.automaticDayType = automaticDayType
        self.initialDayType = initialDayType
        self.referenceDateOverride = referenceDateOverride
        _browsingDayType = State(initialValue: initialDayType)
    }

    private var isBrowsingOtherDay: Bool {
        browsingDayType != activeDayType
    }

    var body: some View {
        NavigationStack {
            Group {
                if let referenceDateOverride {
                    sheetContent(referenceDate: referenceDateOverride)
                } else {
                    TimelineView(.periodic(from: Schedule.alignedTimelineEpoch, by: 1)) { context in
                        sheetContent(referenceDate: context.date)
                    }
                }
            }
            .onChange(of: activeDayType) { oldValue, newValue in
                if browsingDayType == oldValue {
                    browsingDayType = newValue
                }
            }
            .navigationTitle(BusScheduleStrings.fullSchedule)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(BusScheduleStrings.done) {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func sheetContent(referenceDate: Date) -> some View {
        VStack(spacing: 12) {
            dayTypePicker

            if isBrowsingOtherDay {
                HStack(spacing: 6) {
                    Image(systemName: "eye")
                        .font(.system(size: 11, weight: .semibold))
                    Text(BusScheduleStrings.browsingOnlyNote)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
                .transition(.opacity)
            } else {
                OppositeRouteLiveCard(
                    location: $location,
                    dayType: activeDayType,
                    isCompact: true,
                    referenceDate: referenceDate
                )
            }

            PairedTimetableCard(
                location: $location,
                dayType: browsingDayType,
                expandsVertically: true,
                isPreviewOnly: isBrowsingOtherDay,
                referenceDate: referenceDate
            )
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .animation(.easeInOut(duration: 0.2), value: isBrowsingOtherDay)
    }

    private var dayTypePicker: some View {
        ZStack {
            GeometryReader { proxy in
                let segmentWidth = proxy.size.width / 3
                let xOffset = CGFloat(index(of: browsingDayType)) * segmentWidth
                let indicatorColor: Color = isBrowsingOtherDay ? .orange : .indigo

                Capsule()
                    .fill(indicatorColor)
                    .frame(width: segmentWidth - 8, height: proxy.size.height - 8)
                    .offset(x: xOffset + 4, y: 4)
                    .shadow(color: indicatorColor.opacity(0.28), radius: 6, x: 0, y: 2)
                    .animation(.spring(response: 0.36, dampingFraction: 0.85), value: browsingDayType)
            }

            HStack(spacing: 0) {
                segmentButton(title: BusScheduleStrings.weekday, shortTitle: nil, target: .weekday)
                segmentButton(title: BusScheduleStrings.saturday, shortTitle: nil, target: .saturday)
                segmentButton(
                    title: BusScheduleStrings.sunHoliday,
                    shortTitle: BusScheduleStrings.holiday,
                    target: .sundayOrHoliday
                )
            }
        }
        .frame(height: 40)
        .background(GlassCapsuleBackground(fallbackStroke: .subtleBorder))
        .clipShape(Capsule())
        .sensoryFeedback(.selection, trigger: browsingDayType)
    }

    private func segmentButton(title: String, shortTitle: String?, target: DayType) -> some View {
        let isSelected = browsingDayType == target
        let isActiveToday = target == activeDayType

        return Button {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
                browsingDayType = target
            }
        } label: {
            HStack(spacing: 4) {
                if isActiveToday {
                    Circle()
                        .fill(isSelected ? Color.white.opacity(0.9) : Color.indigo.opacity(0.75))
                        .frame(width: 5, height: 5)
                }

                ViewThatFits(in: .horizontal) {
                    segmentText(title, selected: isSelected)
                        .fixedSize(horizontal: true, vertical: false)

                    if let shortTitle {
                        segmentText(shortTitle, selected: isSelected)
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    segmentText(shortTitle ?? title, selected: isSelected)
                        .minimumScaleFactor(0.75)
                }
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func segmentText(_ text: String, selected: Bool) -> some View {
        Text(text)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundColor(selected ? .white : .secondary)
            .lineLimit(1)
    }

    private func index(of type: DayType) -> Int {
        switch type {
        case .weekday: return 0
        case .saturday: return 1
        case .sundayOrHoliday: return 2
        }
    }
}

#Preview {
    TimetableSheetView(
        location: .constant(.phIINewCampus),
        activeDayType: .weekday,
        automaticDayType: .weekday,
        initialDayType: .weekday
    )
}
