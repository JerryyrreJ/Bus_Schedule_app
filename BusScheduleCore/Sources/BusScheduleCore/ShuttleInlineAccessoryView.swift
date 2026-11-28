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

    nonisolated public static func inlineContent(
        for entry: ShuttleEntry,
        isCompactWatch: Bool
    ) -> (text: String, systemImage: String) {
        let state = entry.nextDepartureState(for: entry.primaryRoute)
        let route = WidgetTheme.tightRouteLabel(for: entry.primaryRoute)
        let separator = isCompactWatch ? " " : " · "

        switch state {
        case let .scheduled(_, departureSeconds):
            let remaining = Schedule.secondsRemaining(
                until: departureSeconds,
                from: entry.currentSecondsFromMidnight
            )
            return (
                "\(route)\(separator)\(CountdownFormatter.widgetString(forSeconds: remaining))",
                WidgetTheme.busSymbol
            )
        case .returnImmediately:
            return (
                "\(route)\(separator)\(BusScheduleStrings.loop)",
                "arrow.triangle.2.circlepath"
            )
        case .noMoreBuses:
            let startText = entry.tomorrowFirstServiceStart(for: entry.primaryRoute)?
                .compactDisplayText ?? BusScheduleStrings.done
            return (
                "\(route)\(separator)\(startText)",
                "moon.fill"
            )
        }
    }

    public var body: some View {
        #if os(watchOS)
        let content = Self.inlineContent(for: entry, isCompactWatch: true)
        #else
        let content = Self.inlineContent(for: entry, isCompactWatch: false)
        #endif
        Label(content.text, systemImage: content.systemImage)
    }
}
