//
//  Provider.swift
//  BusScheduleCore
//
//  Shared TimelineProvider for iPhone Widget Extension and watchOS
//  complications. Both targets register their own Widget definitions but
//  pull from the same Provider so the timeline shape stays consistent.
//

import WidgetKit
import Foundation

public struct ShuttleEntry: TimelineEntry {
    public let date: Date
    public let primaryRoute: Location
    public let dayType: DayType
    public let isManualOverride: Bool
    public let calendar: Calendar
    #if DEBUG
    /// Layout fixtures only; never present in a Release build or persisted.
    public var previewCountdownSeconds: Int?
    #endif

    public init(
        date: Date,
        primaryRoute: Location,
        dayType: DayType,
        isManualOverride: Bool,
        calendar: Calendar = Schedule.campusCalendar
    ) {
        self.date = date
        self.primaryRoute = primaryRoute
        self.dayType = dayType
        self.isManualOverride = isManualOverride
        self.calendar = calendar
    }

    public var currentSecondsFromMidnight: Int {
        Schedule.secondsFromMidnight(for: date, calendar: calendar)
    }

    public var returnImmediatelyDeadline: String? {
        Schedule.returnImmediatelyDeadline(
            dayType: dayType,
            currentSecondsFromMidnight: currentSecondsFromMidnight
        )
    }

    public func nextDepartureState(for route: Location) -> NextDepartureState {
        #if DEBUG
        if let seconds = previewCountdownSeconds {
            return .scheduled(time: previewTime(after: seconds), departureSecondsFromMidnight: currentSecondsFromMidnight + seconds)
        }
        #endif
        return Schedule.nextDepartureState(for: route, dayType: dayType, currentSecondsFromMidnight: currentSecondsFromMidnight)
    }

    public func upcomingDepartures(for route: Location, limit: Int) -> [String] {
        #if DEBUG
        if let seconds = previewCountdownSeconds {
            return (0..<max(0, limit)).map { previewTime(after: seconds + ($0 + 1) * 1800) }
        }
        #endif
        return Schedule.upcomingDepartures(for: route, dayType: dayType, currentSecondsFromMidnight: currentSecondsFromMidnight, limit: limit)
    }

    public func tomorrowFirstServiceStart(for route: Location) -> ServiceStart? {
        Schedule.tomorrowFirstServiceStart(for: route, after: date, calendar: calendar)
    }

    public func circularComplicationState(for route: Location) -> CircularComplicationState {
        Schedule.circularComplicationState(for: route, dayType: dayType, at: date, calendar: calendar)
    }

    #if DEBUG
    private func previewTime(after seconds: Int) -> String {
        let components = calendar.dateComponents([.hour, .minute], from: date.addingTimeInterval(TimeInterval(seconds)))
        return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
    }
    #endif
}

public struct ShuttleProvider: TimelineProvider {
    public typealias Entry = ShuttleEntry

    public init() {}

    public func placeholder(in context: Context) -> ShuttleEntry {
        Self.placeholderEntry()
    }

    public static func placeholderEntry() -> ShuttleEntry {
        let now = Date()
        let representativeDate = Schedule.campusCalendar.date(
            bySettingHour: 8,
            minute: 2,
            second: 0,
            of: now
        ) ?? now
        return ShuttleEntry(
            date: representativeDate,
            primaryRoute: .phIINewCampus,
            dayType: .weekday,
            isManualOverride: false
        )
    }

    public func getSnapshot(in context: Context, completion: @escaping (ShuttleEntry) -> Void) {
        completion(Self.snapshot(at: Date()))
    }

    public func getTimeline(in context: Context, completion: @escaping (Timeline<ShuttleEntry>) -> Void) {
        completion(Self.makeTimeline(from: Date()))
    }

    /// Builds a single entry for the given moment. Exposed so the
    /// intent-based provider in the widget target can reuse the same logic.
    public static func snapshot(
        at date: Date,
        calendar: Calendar = Schedule.campusCalendar
    ) -> ShuttleEntry {
        let store = SharedStore.preferenceStore
        let overrideSnapshot = store.overrideSnapshot()
        return makeEntry(
            at: date,
            primaryRoute: store.primaryRoute,
            calendar: calendar
        ) { targetDate in
            overrideSnapshot.effectiveDayType(for: targetDate, calendar: calendar)
        }
    }

    /// Builds a 4-hour timeline aligned to exact `:00` whole-minute boundaries so
    /// scheduled departures (HH:mm:00) and midnight rollovers transition on the
    /// exact second instead of lagging by arbitrary sub-minute or 5-minute offsets.
    public static func makeTimeline(from now: Date) -> Timeline<ShuttleEntry> {
        let store = SharedStore.preferenceStore
        let route = store.primaryRoute
        let overrideSnapshot = store.overrideSnapshot()
        return makeTimeline(from: now, primaryRoute: route) { date in
            overrideSnapshot.effectiveDayType(for: date)
        }
    }

    static func makeTimeline(
        from now: Date,
        primaryRoute: Location,
        calendar: Calendar = Schedule.campusCalendar,
        resolveDayType: (Date) -> (dayType: DayType, isManualOverride: Bool)
    ) -> Timeline<ShuttleEntry> {
        let endDate = now.addingTimeInterval(4 * 60 * 60)
        var entries: [ShuttleEntry] = []
        entries.reserveCapacity(242)

        entries.append(makeEntry(
            at: now,
            primaryRoute: primaryRoute,
            calendar: calendar,
            resolveDayType: resolveDayType
        ))

        let firstMinuteTimestamp = floor(now.timeIntervalSince1970 / 60.0) * 60.0 + 60.0
        var cursor = Date(timeIntervalSince1970: firstMinuteTimestamp)

        while cursor <= endDate {
            entries.append(makeEntry(
                at: cursor,
                primaryRoute: primaryRoute,
                calendar: calendar,
                resolveDayType: resolveDayType
            ))
            cursor = cursor.addingTimeInterval(60)
        }

        return Timeline(entries: entries, policy: .after(endDate))
    }

    /// Builds a bounded watchOS complication timeline from persisted preferences,
    /// snapshotting UserDefaults once instead of reading per entry.
    public static func makeComplicationTimeline(from now: Date) -> Timeline<ShuttleEntry> {
        let store = SharedStore.preferenceStore
        let route = store.primaryRoute
        let overrideSnapshot = store.overrideSnapshot()
        return makeComplicationTimeline(from: now, primaryRoute: route) { date in
            overrideSnapshot.effectiveDayType(for: date)
        }
    }

    /// Bound the number of entries, then ask WidgetKit to reload when they end.
    /// Inject the resolver so tests do not need an entitled App Group container.
    public static func makeComplicationTimeline(
        from now: Date,
        primaryRoute: Location,
        calendar: Calendar = Schedule.campusCalendar,
        resolveDayType: (Date) -> (dayType: DayType, isManualOverride: Bool)
    ) -> Timeline<ShuttleEntry> {
        let horizon = now.addingTimeInterval(6 * 60 * 60)
        var currentEntry = makeEntry(
            at: now,
            primaryRoute: primaryRoute,
            calendar: calendar,
            resolveDayType: resolveDayType
        )
        var entries: [ShuttleEntry] = []
        entries.reserveCapacity(60)
        entries.append(currentEntry)

        while entries.count < 60, currentEntry.date < horizon {
            guard let boundary = Schedule.nextInterestingRefreshDate(
                for: primaryRoute,
                dayType: currentEntry.dayType,
                after: currentEntry.date,
                calendar: calendar
            ), boundary > currentEntry.date else { break }
            let next = min(boundary, horizon)
            currentEntry = makeEntry(
                at: next,
                primaryRoute: primaryRoute,
                calendar: calendar,
                resolveDayType: resolveDayType
            )
            entries.append(currentEntry)
        }
        return Timeline(entries: entries, policy: .atEnd)
    }

    private static func makeEntry(
        at date: Date,
        primaryRoute: Location,
        calendar: Calendar,
        resolveDayType: (Date) -> (dayType: DayType, isManualOverride: Bool)
    ) -> ShuttleEntry {
        let resolved = resolveDayType(date)
        return ShuttleEntry(
            date: date,
            primaryRoute: primaryRoute,
            dayType: resolved.dayType,
            isManualOverride: resolved.isManualOverride,
            calendar: calendar
        )
    }

}

