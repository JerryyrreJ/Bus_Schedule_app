//
//  OppositeRouteLiveCard.swift
//  Bus_Schedule
//
//  Compact live card showing the opposite direction's next departure
//  with one-tap primary route swap.
//

import SwiftUI
import BusScheduleCore

struct OppositeRouteLiveCard: View {
    @Binding var location: Location
    let dayType: DayType
    var isManualOverride: Bool = false
    var isCompact: Bool = false
    let referenceDate: Date

    private var oppositeLocation: Location {
        WidgetTheme.opposite(of: location)
    }

    private var accentColor: Color {
        WidgetTheme.accentColor(for: oppositeLocation)
    }

    var body: some View {
        let currentSeconds = Schedule.secondsFromMidnight(for: referenceDate)
        let state = Schedule.nextDepartureState(
            for: oppositeLocation,
            dayType: dayType,
            currentSecondsFromMidnight: currentSeconds
        )

        Button {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.85)) {
                location = oppositeLocation
            }
        } label: {
            HStack(spacing: 12) {
                Capsule()
                    .fill(accentColor)
                    .frame(width: 3.5)
                    .padding(.vertical, 2)

                VStack(alignment: .leading, spacing: isCompact ? 6 : 10) {
                    headerRow

                    bodyRow(state: state, currentSeconds: currentSeconds)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, isCompact ? 12 : 15)
            .padding(.vertical, isCompact ? 10 : 13)
            .fixedSize(horizontal: false, vertical: true)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.secondary.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var headerRow: some View {
        HStack(spacing: 6) {
            Text(BusScheduleStrings.returnRoute)
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(1.4)
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text("·")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)

            Text(WidgetTheme.routeLabel(for: oppositeLocation))
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 6)

            HStack(spacing: 4) {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 9.5, weight: .bold))
                Text(BusScheduleStrings.swap)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(accentColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(accentColor.opacity(0.13))
            )
        }
    }

    @ViewBuilder
    private func bodyRow(state: NextDepartureState, currentSeconds: Int) -> some View {
        switch state {
        case let .scheduled(time, departureSeconds):
            let remaining = Schedule.secondsRemaining(until: departureSeconds, from: currentSeconds)
            let urgency = WidgetUrgency.from(secondsRemaining: remaining)
            let upcoming = Schedule.upcomingDepartures(
                for: oppositeLocation,
                dayType: dayType,
                currentSecondsFromMidnight: currentSeconds,
                limit: 2
            )

            HStack(alignment: .lastTextBaseline, spacing: 10) {
                Text(time)
                    .font(.system(size: isCompact ? 26 : 32, weight: .light, design: .rounded))
                    .monospacedDigit()
                    .kerning(-1)
                    .foregroundStyle(urgency == .critical ? Color.red : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(CountdownFormatter.detailedString(forSeconds: remaining))
                    .font(.system(size: isCompact ? 13.5 : 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(WidgetTheme.countdownColor(for: urgency, location: oppositeLocation))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Spacer(minLength: 6)

                if !upcoming.isEmpty {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(BusScheduleStrings.then)
                            .font(.system(size: 9, weight: .heavy))
                            .tracking(1.0)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text(upcoming.joined(separator: " · "))
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }

        case .returnImmediately:
            let deadline = Schedule.returnImmediatelyDeadline(
                dayType: dayType,
                currentSecondsFromMidnight: currentSeconds
            )

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color.green)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Color.green.opacity(0.15)))

                        Text(BusScheduleStrings.returnImmediately)
                            .font(.system(size: isCompact ? 18 : 21, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.green)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }

                    Text(BusScheduleStrings.continuousShuttleShort)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Spacer(minLength: 6)

                if let deadline {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(BusScheduleStrings.untilUpper)
                            .font(.system(size: 9, weight: .heavy))
                            .tracking(1.0)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text(deadline)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                }
            }

        case .noMoreBuses:
            let nextDay = Schedule.nextServiceDay(
                after: referenceDate,
                currentDayType: dayType,
                isManualOverride: isManualOverride
            )
            let tomorrowStart = Schedule.firstServiceStart(
                for: oppositeLocation,
                dayType: nextDay.dayType
            )
            let lastToday = Schedule.lastDeparture(for: oppositeLocation, dayType: dayType)

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(BusScheduleStrings.serviceEnded)
                        .font(.system(size: isCompact ? 15 : 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    if let lastToday {
                        Text(BusScheduleStrings.lastTodayWas(lastToday))
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary.opacity(0.85))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }

                Spacer(minLength: 6)

                if let tomorrowStart {
                    VStack(alignment: .trailing, spacing: 1) {
                        HStack(spacing: 3) {
                            Text(BusScheduleStrings.firstTomorrow)
                                .font(.system(size: 9, weight: .heavy))
                                .tracking(0.8)
                                .foregroundStyle(.secondary)
                            if case .returnImmediately = tomorrowStart {
                                Text("· \(BusScheduleStrings.loop)")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(Color.green)
                            }
                        }
                        .lineLimit(1)

                        Text(tomorrowStart.compactDisplayText)
                            .font(.system(size: 17, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }
}
