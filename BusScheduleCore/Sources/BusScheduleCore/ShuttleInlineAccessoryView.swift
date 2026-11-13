//
//  ShuttleInlineAccessoryView.swift
//  BusScheduleCore
//
//  Shared single-line accessory view for both the iOS lock screen inline widget
//  and the watchOS accessoryInline complication.
//

import SwiftUI

public struct ShuttleInlineAccessoryView: View {
    public let entry: ShuttleEntry

    public init(entry: ShuttleEntry) {
        self.entry = entry
    }

    public var body: some View {
        let state = entry.nextDepartureState(for: entry.primaryRoute)
        let route = WidgetTheme.minimalRouteLabel(for: entry.primaryRoute)

        switch state {
        case let .scheduled(_, departureSeconds):
            let remaining = Schedule.secondsRemaining(
                until: departureSeconds,
                from: entry.currentSecondsFromMidnight
            )
            Label(
                "\(route) · \(CountdownFormatter.widgetString(forSeconds: remaining))",
                systemImage: WidgetTheme.busSymbol
            )
        case .returnImmediately:
            Label("\(route) · \(BusScheduleStrings.loop)", systemImage: "arrow.triangle.2.circlepath")
        case .noMoreBuses:
            let nextDay = Schedule.nextServiceDay(
                after: entry.date,
                currentDayType: entry.dayType,
                isManualOverride: entry.isManualOverride
            )
            let startText = Schedule.firstServiceStart(
                for: entry.primaryRoute,
                dayType: nextDay.dayType
            )?.compactDisplayText ?? BusScheduleStrings.done
            Label("\(route) · \(startText)", systemImage: "moon.fill")
        }
    }
}
