import SwiftUI
import BusScheduleCore

/// Right-page / companion departure board designed for iPhone Duo's unfolded
/// display and wide regular windows:
///   1. Live opposite-campus card with one-tap primary route swap
///   2. Paired Phase II ↔ Phase I timetable with Remaining / All filter
struct DuoCompanionBoard: View {
    @Binding var location: Location
    let dayType: DayType
    var expandsVertically: Bool = true
    var isPreviewOnly: Bool = false
    var referenceDateOverride: Date? = nil

    var body: some View {
        if let referenceDateOverride {
            content(for: referenceDateOverride)
        } else {
            TimelineView(.periodic(from: Schedule.alignedTimelineEpoch, by: 1)) { context in
                content(for: context.date)
            }
        }
    }

    private func content(for referenceDate: Date) -> some View {
        VStack(spacing: 14) {
            OppositeRouteLiveCard(
                location: $location,
                dayType: dayType,
                referenceDate: referenceDate
            )

            PairedTimetableCard(
                location: $location,
                dayType: dayType,
                expandsVertically: expandsVertically,
                isPreviewOnly: isPreviewOnly,
                referenceDate: referenceDate
            )
        }
        .frame(maxWidth: .infinity, maxHeight: expandsVertically ? .infinity : nil, alignment: .top)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

// MARK: - Hinge-Safe Spine Divider

struct HingeSpineDivider: View {
    var body: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: Color.primary.opacity(0.0), location: 0.0),
                        .init(color: Color.primary.opacity(0.11), location: 0.14),
                        .init(color: Color.primary.opacity(0.11), location: 0.86),
                        .init(color: Color.primary.opacity(0.0), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 1)
            .padding(.vertical, 12)
            .frame(width: 36)
            .accessibilityHidden(true)
    }
}

// MARK: - Compact Landscape Right Column

struct CompactLandscapeCompanionColumn: View {
    @Binding var location: Location
    let dayType: DayType
    let activeDayType: DayType
    let automaticDayType: DayType
    var isManualOverride: Bool = false
    @ObservedObject var reminderScheduler: LocalBusReminderScheduler
    @Binding var dayTypeBinding: DayType
    var onApplyToToday: (DayType) -> Void
    var onBackToToday: () -> Void
    var onResetToAuto: () -> Void
    var referenceDateOverride: Date? = nil

    private var isPreviewingOtherDay: Bool {
        dayType != activeDayType
    }

    var body: some View {
        if let referenceDateOverride {
            content(for: referenceDateOverride)
        } else {
            TimelineView(.periodic(from: Schedule.alignedTimelineEpoch, by: 1)) { context in
                content(for: context.date)
            }
        }
    }

    private func content(for referenceDate: Date) -> some View {
        let currentSeconds = Schedule.secondsFromMidnight(for: referenceDate)
        let primaryState = Schedule.nextDepartureState(
            for: location,
            dayType: dayType,
            currentSecondsFromMidnight: currentSeconds
        )
        let upcoming: [String] = {
            guard case .scheduled = primaryState else { return [] }
            return Schedule.upcomingDepartures(
                for: location,
                dayType: dayType,
                currentSecondsFromMidnight: currentSeconds,
                limit: 3
            )
        }()
        let nextTime: String? = {
            if case let .scheduled(time, _) = primaryState { return time }
            return nil
        }()

        return VStack(spacing: 12) {
            OppositeRouteLiveCard(
                location: $location,
                dayType: dayType,
                isCompact: true,
                referenceDate: referenceDate
            )

            if let nextTime {
                compactUpcomingStrip(nextTime: nextTime, upcoming: upcoming)
            }

            Spacer(minLength: 4)

            VStack(spacing: 8) {
                if !isPreviewingOtherDay {
                    BusReminderButton(
                        location: location,
                        dayType: activeDayType,
                        scheduler: reminderScheduler,
                        isCompact: true,
                        referenceDateOverride: referenceDate
                    )
                }

                DayTypeToggleView(
                    dayType: $dayTypeBinding,
                    activeDayType: activeDayType,
                    automaticDayType: automaticDayType,
                    isManualOverride: isManualOverride,
                    isCompact: true,
                    onApplyToToday: onApplyToToday,
                    onBackToToday: onBackToToday,
                    onResetToAuto: onResetToAuto
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func compactUpcomingStrip(nextTime: String, upcoming: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(BusScheduleStrings.upcoming)
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(2.0)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .lineLimit(1)
                .padding(.leading, 4)

            HStack(spacing: 0) {
                ForEach(Array(upcoming.enumerated()), id: \.offset) { index, time in
                    VStack(spacing: 1) {
                        Text(time)
                            .font(.system(size: 16, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(CountdownFormatter.relativeMinutesString(from: nextTime, to: time))
                            .font(.system(size: 10.5))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)

                    if index < upcoming.count - 1 {
                        Rectangle()
                            .fill(Color.secondary.opacity(0.15))
                            .frame(width: 1, height: 22)
                    }
                }

                if upcoming.isEmpty {
                    Text("—")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.secondary.opacity(0.08))
            )
        }
    }
}
