//
//  ComplicationViews.swift
//  Bus_ScheduleWatchWidget
//
//  Four watchOS complication views. The system renders them in vibrant
//  white-on-blur — we use foregroundStyle(.primary)/.secondary instead of
//  raw colors so the wallpaper-tinted look comes through correctly.
//

import SwiftUI
import WidgetKit
import BusScheduleCore

// MARK: - Circular

struct WatchCircularView: View {
    let entry: ShuttleEntry

    private var state: CircularComplicationState {
        #if DEBUG
        if let seconds = entry.previewCountdownSeconds {
            return .beforeFirstDeparture(departureTime: "22:08", departureDate: entry.date.addingTimeInterval(TimeInterval(seconds)))
        }
        #endif
        return entry.circularComplicationState(for: entry.primaryRoute)
    }

    var body: some View {
        switch state {
        case let .scheduled(_, departureDate, gaugeStartDate):
            if let gaugeStartDate, gaugeStartDate < departureDate {
                ProgressView(timerInterval: gaugeStartDate...departureDate, countsDown: false) {
                    Image(systemName: WidgetTheme.busSymbol)
                } currentValueLabel: {
                    circularCountdownLabel(departureDate: departureDate)
                }
                .progressViewStyle(.circular)
                .tint(.primary)
            } else {
                staticRing(symbol: WidgetTheme.busSymbol) {
                    circularCountdownLabel(departureDate: departureDate)
                }
            }

        case .returnImmediately:
            Gauge(value: 1) {
                Image(systemName: "arrow.triangle.2.circlepath")
            } currentValueLabel: {
                circularStatusLabel(primary: BusScheduleStrings.loop)
            }
            .gaugeStyle(.accessoryCircular)
            .tint(.primary)

        case let .beforeFirstDeparture(_, departureDate):
            staticRing(symbol: WidgetTheme.busSymbol) {
                circularCountdownLabel(departureDate: departureDate)
            }

        case .noMoreBuses:
            let serviceStart = entry.tomorrowFirstServiceStart(for: entry.primaryRoute)
            staticRing(symbol: "moon.fill") {
                circularStatusLabel(primary: serviceStart?.compactDisplayText ?? BusScheduleStrings.done)
            }
        }
    }

    private func circularCountdownLabel(departureDate: Date) -> some View {
        let remaining = Schedule.secondsRemaining(until: departureDate, from: entry.date)
        let minutes = CountdownFormatter.widgetMinutes(forSeconds: remaining)
        return VStack(spacing: -1.5) {
            if minutes >= 60 && minutes % 60 != 0 {
                Text("\(minutes / 60)h")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                Text(String(format: "%02dm", minutes % 60))
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
            } else {
                Text(CountdownFormatter.widgetString(forSeconds: remaining))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(BusScheduleStrings.leavesIn) \(CountdownFormatter.widgetString(forSeconds: remaining))")
    }

    private func circularStatusLabel(primary: String) -> some View {
        Text(primary)
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .padding(.horizontal, 2)
    }

    private func staticRing<Content: View>(
        symbol: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Gauge(value: 0.01) {
            Image(systemName: symbol)
        } currentValueLabel: {
            content()
        }
        .gaugeStyle(.accessoryCircular)
        .tint(.secondary.opacity(0.35))
    }
}

// MARK: - Rectangular

struct WatchRectangularView: View {
    let entry: ShuttleEntry

    var body: some View {
        let state = entry.nextDepartureState(for: entry.primaryRoute)
        let isScheduled: Bool = {
            if case .scheduled = state { return true }
            return false
        }()

        VStack(alignment: .leading, spacing: isScheduled ? 1.5 : 0.5) {
            HStack(spacing: 4) {
                Image(systemName: WidgetTheme.busSymbol)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(WidgetTheme.minimalRouteLabel(for: entry.primaryRoute))
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                if case let .scheduled(time, _) = state {
                    Text(time)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .foregroundStyle(.secondary)

            headline(for: state)
                .frame(maxWidth: .infinity, alignment: .leading)
            statusDetail(for: state)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func headline(for state: NextDepartureState) -> some View {
        switch state {
        case let .scheduled(_, departureSeconds):
            let remaining = Schedule.secondsRemaining(
                until: departureSeconds,
                from: entry.currentSecondsFromMidnight
            )
            Text(CountdownFormatter.widgetString(forSeconds: remaining))
                .font(.system(size: 23, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)

        case .returnImmediately:
            Text(BusScheduleStrings.loopActive)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)

        case .noMoreBuses:
            Text(BusScheduleStrings.serviceEnded)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    @ViewBuilder
    private func statusDetail(for state: NextDepartureState) -> some View {
        switch state {
        case .scheduled:
            EmptyView()

        case .returnImmediately:
            if let deadline = entry.returnImmediatelyDeadline {
                (Text(BusScheduleStrings.untilLowerPrefix + " ")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                + Text(deadline)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

        case .noMoreBuses:
            if let serviceStart = entry.tomorrowFirstServiceStart(for: entry.primaryRoute) {
                (Text(BusScheduleStrings.tmrwPrefix + " ")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                + Text(serviceStart.displayText)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
    }
}

// MARK: - Inline

struct WatchInlineView: View {
    let entry: ShuttleEntry

    var body: some View {
        ShuttleInlineAccessoryView(entry: entry)
    }
}

// MARK: - Corner (watchOS-only)

/// Corner complication for the Infograph face. Renders the countdown along the
/// curved edge with the bus icon as the inner gauge label.
struct WatchCornerView: View {
    let entry: ShuttleEntry

    var body: some View {
        let state = entry.nextDepartureState(for: entry.primaryRoute)

        switch state {
        case let .scheduled(_, departureSeconds):
            let remaining = Schedule.secondsRemaining(
                until: departureSeconds,
                from: entry.currentSecondsFromMidnight
            )
            Image(systemName: WidgetTheme.busSymbol)
                .font(.system(size: 14, weight: .semibold))
                .widgetLabel {
                    Text(CountdownFormatter.widgetString(forSeconds: remaining))
                        .monospacedDigit()
                }

        case .returnImmediately:
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 14, weight: .semibold))
                .widgetLabel {
                    Text(BusScheduleStrings.loop)
                }

        case .noMoreBuses:
            let startText = entry.tomorrowFirstServiceStart(for: entry.primaryRoute)?
                .compactDisplayText ?? BusScheduleStrings.done
            Image(systemName: "moon.fill")
                .font(.system(size: 14, weight: .semibold))
                .widgetLabel {
                    Text(startText)
                        .monospacedDigit()
                }
        }
    }
}
