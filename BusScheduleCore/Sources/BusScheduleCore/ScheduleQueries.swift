//
//  ScheduleQueries.swift
//  BusScheduleCore
//
//  Schedule extensions used by widgets / watch app: end-of-service detection,
//  Return Immediately deadline lookup, urgency thresholds, tomorrow's first-bus.
//

import Foundation

public enum WidgetUrgency: Sendable {
    case normal     // > 5 min remaining
    case warm       // 3 < t ≤ 5 min
    case critical   // ≤ 3 min

    public static func from(secondsRemaining: Int) -> WidgetUrgency {
        if secondsRemaining <= 3 * 60  { return .critical }
        if secondsRemaining <= 5 * 60  { return .warm }
        return .normal
    }
}

public enum CircularComplicationState: Sendable {
    case scheduled(
        departureTime: String,
        departureDate: Date,
        gaugeStartDate: Date?
    )
    case beforeFirstDeparture(
        departureTime: String,
        departureDate: Date
    )
    case returnImmediately
    case noMoreBuses
}

public enum ServiceStart: Sendable, Equatable {
    case scheduled(time: String)
    case returnImmediately(startTime: String)

    public var displayText: String {
        switch self {
        case let .scheduled(time):
            return time
        case let .returnImmediately(startTime):
            return BusScheduleStrings.serviceStartLoop(startTime)
        }
    }

    public var compactDisplayText: String {
        switch self {
        case let .scheduled(time):
            return time
        case let .returnImmediately(startTime):
            return startTime
        }
    }
}

public enum TimetableRowStatus: Sendable, Equatable {
    case past
    case activeLoop
    case nextPrimary
    case upcoming
}

public struct TimetableRow: Identifiable, Sendable, Equatable {
    public let id: Int
    public let phIITime: String?
    public let phITime: String?
    public let isPhIReturnImmediately: Bool
    public let isPhIIPast: Bool
    public let isPhIPast: Bool
    public let status: TimetableRowStatus

    public var isHighlighted: Bool {
        status == .activeLoop || status == .nextPrimary
    }
}

public extension Schedule {

    static func firstServiceStart(for location: Location, dayType: DayType) -> ServiceStart? {
        compiled(dayType).firstServiceStart(for: location)
    }

    static func lastDeparture(for location: Location, dayType: DayType) -> String? {
        compiled(dayType).departures(for: location).last?.time
    }

    static func returnImmediatelyDeadline(
        dayType: DayType,
        currentSecondsFromMidnight: Int
    ) -> String? {
        activeReturnImmediatelyWindow(
            for: dayType,
            currentSecondsFromMidnight: currentSecondsFromMidnight
        )?.endTime
    }

    static func nextServiceDay(
        after referenceDate: Date,
        calendar: Calendar = campusCalendar
    ) -> (dayType: DayType, date: Date) {
        // Overrides expire at midnight, so tomorrow always uses its automatic type.
        let tomorrow = SharedStore.nextStartOfDay(after: referenceDate, calendar: calendar)
        return (DayType.automatic(for: tomorrow, calendar: calendar), tomorrow)
    }

    static func tomorrowFirstServiceStart(
        for location: Location,
        after referenceDate: Date,
        calendar: Calendar = campusCalendar
    ) -> ServiceStart? {
        firstServiceStart(
            for: location,
            dayType: nextServiceDay(after: referenceDate, calendar: calendar).dayType
        )
    }

    static func date(
        atSecondsFromMidnight seconds: Int,
        on referenceDate: Date,
        calendar: Calendar = campusCalendar
    ) -> Date? {
        guard (0..<86_400).contains(seconds) else { return nil }
        return calendar.date(
            bySettingHour: seconds / 3600,
            minute: (seconds % 3600) / 60,
            second: seconds % 60,
            of: referenceDate
        )
    }

    static func secondsFromMidnight(for date: Date, calendar: Calendar = campusCalendar) -> Int {
        let components = calendar.dateComponents([.hour, .minute, .second], from: date)
        return (components.hour ?? 0) * 3600 + (components.minute ?? 0) * 60 + (components.second ?? 0)
    }

    static func secondsRemaining(
        until departureSecondsFromMidnight: Int,
        from currentSecondsFromMidnight: Int
    ) -> Int {
        max(0, departureSecondsFromMidnight - currentSecondsFromMidnight)
    }

    /// Sub-second-safe remaining seconds until `departureDate`, rounded up to the
    /// next whole second so countdown labels never show `"Now"` before departure.
    static func secondsRemaining(until departureDate: Date, from referenceDate: Date) -> Int {
        let delta = departureDate.timeIntervalSince(referenceDate)
        guard delta.isFinite, delta > 0 else { return 0 }
        return Int(min(ceil(delta), Double(Int.max)))
    }

    static func nextScheduledDeparture(
        for location: Location,
        dayType: DayType,
        currentSecondsFromMidnight: Int
    ) -> (time: String, departureSecondsFromMidnight: Int)? {
        let departures = compiled(dayType).departures(for: location)
        let index = firstDepartureIndex(in: departures, after: currentSecondsFromMidnight)
        guard index < departures.count else { return nil }
        let next = departures[index]
        return (next.time, next.seconds)
    }

    static func circularComplicationState(
        for location: Location,
        dayType: DayType,
        at date: Date,
        calendar: Calendar = campusCalendar
    ) -> CircularComplicationState {
        let currentSecondsFromMidnight = secondsFromMidnight(for: date, calendar: calendar)

        if location == .phIParkingLot,
           activeReturnImmediatelyWindow(for: dayType, currentSecondsFromMidnight: currentSecondsFromMidnight) != nil {
            return .returnImmediately
        }

        let departures = compiled(dayType).departures(for: location)
        let nextIndex = firstDepartureIndex(in: departures, after: currentSecondsFromMidnight)
        guard nextIndex < departures.count else {
            return .noMoreBuses
        }

        let next = departures[nextIndex]
        guard let departureDate = self.date(
            atSecondsFromMidnight: next.seconds,
            on: date,
            calendar: calendar
        ) else {
            return .noMoreBuses
        }

        if nextIndex > 0,
           let gaugeStartDate = self.date(
               atSecondsFromMidnight: departures[nextIndex - 1].seconds,
               on: date,
               calendar: calendar
           ),
           gaugeStartDate < departureDate {
            return .scheduled(
                departureTime: next.time,
                departureDate: departureDate,
                gaugeStartDate: gaugeStartDate
            )
        }

        return .beforeFirstDeparture(
            departureTime: next.time,
            departureDate: departureDate
        )
    }

    static func nextInterestingRefreshDate(
        for location: Location,
        dayType: DayType,
        after date: Date,
        calendar: Calendar = campusCalendar
    ) -> Date? {
        let currentSeconds = secondsFromMidnight(for: date, calendar: calendar)
        var earliest: Date?

        func consider(_ candidate: Date?) {
            guard let candidate, candidate > date else { return }
            if let current = earliest {
                if candidate < current {
                    earliest = candidate
                }
            } else {
                earliest = candidate
            }
        }

        // Midnight changes the effective day type, override validity and "tomorrow".
        consider(SharedStore.nextStartOfDay(after: date, calendar: calendar))

        if location == .phIParkingLot,
           let activeWindow = activeReturnImmediatelyWindow(
               for: dayType,
               currentSecondsFromMidnight: currentSeconds
           ) {
            consider(self.date(
                atSecondsFromMidnight: activeWindow.endSeconds,
                on: date,
                calendar: calendar
            ))
        } else if let next = nextScheduledDeparture(
            for: location,
            dayType: dayType,
            currentSecondsFromMidnight: currentSeconds
        ), let departureDate = self.date(
            atSecondsFromMidnight: next.departureSecondsFromMidnight,
            on: date,
            calendar: calendar
        ) {
            consider(nextCircularCountdownRefreshDate(
                departureDate: departureDate,
                referenceDate: date
            ))
        }

        // A pickup loop may start before the next fixed-time departure.
        if location == .phIParkingLot {
            for window in compiled(dayType).returnImmediatelyWindows
            where window.startSeconds > currentSeconds {
                consider(self.date(
                    atSecondsFromMidnight: window.startSeconds,
                    on: date,
                    calendar: calendar
                ))
            }
        }

        return earliest
    }

    static func waitProgressFraction(
        for location: Location,
        dayType: DayType,
        currentSecondsFromMidnight: Int,
        beforeFirstFallbackWindowSeconds: Int? = nil
    ) -> Double {
        if location == .phIParkingLot,
           activeReturnImmediatelyWindow(for: dayType, currentSecondsFromMidnight: currentSecondsFromMidnight) != nil {
            return 0
        }

        let departures = compiled(dayType).departures(for: location)
        let nextIndex = firstDepartureIndex(in: departures, after: currentSecondsFromMidnight)
        guard nextIndex < departures.count else {
            return 0
        }

        let departureSecondsFromMidnight = departures[nextIndex].seconds
        if nextIndex > 0 {
            let previousSeconds = departures[nextIndex - 1].seconds
            if departureSecondsFromMidnight > previousSeconds {
                let total = Double(departureSecondsFromMidnight - previousSeconds)
                let elapsed = Double(max(0, currentSecondsFromMidnight - previousSeconds))
                return min(1.0, elapsed / total)
            }
        }

        if let fallback = beforeFirstFallbackWindowSeconds, fallback > 0 {
            let remaining = Double(max(0, departureSecondsFromMidnight - currentSecondsFromMidnight))
            return min(1.0, max(0.0, 1.0 - remaining / Double(fallback)))
        }

        return 0
    }

    private static func nextCircularCountdownRefreshDate(
        departureDate: Date,
        referenceDate: Date
    ) -> Date? {
        let remainingSeconds = secondsRemaining(until: departureDate, from: referenceDate)
        guard remainingSeconds > 0 else { return nil }
        let wholeMinutes = CountdownFormatter.widgetMinutes(forSeconds: remainingSeconds)
        let nextBoundary = wholeMinutes > 1
            ? departureDate.addingTimeInterval(-TimeInterval((wholeMinutes - 1) * 60))
            : departureDate
        return nextBoundary > referenceDate ? nextBoundary : nil
    }

    /// Seconds-from-midnight of the most recent departure that has already left
    /// today, for the given location. Returns `nil` if no bus has left yet
    /// (i.e., we're before the day's first departure). "Return Immediately"
    /// rows are skipped.
    ///
    /// Used to render the wait-progress bar: progress goes from 0 right after
    /// the previous bus leaves to 1 as the next bus arrives.
    static func previousDepartureSeconds(
        for location: Location,
        dayType: DayType,
        currentSecondsFromMidnight: Int
    ) -> Int? {
        let departures = compiled(dayType).departures(for: location)
        let nextIndex = firstDepartureIndex(in: departures, after: currentSecondsFromMidnight)
        return nextIndex > 0 ? departures[nextIndex - 1].seconds : nil
    }

    /// Builds paired Phase II ↔ Phase I timetable rows for the companion schedule board,
    /// marking past runs, upcoming runs, and the single active loop / next primary departure.
    static func timetableRows(
        for primaryLocation: Location,
        dayType: DayType,
        currentSecondsFromMidnight: Int
    ) -> [TimetableRow] {
        let compiledRows = compiled(dayType).timetableRows

        let activeLoopRowID: Int? = primaryLocation == .phIParkingLot
            ? compiledRows.first { $0.isLoopActive(at: currentSecondsFromMidnight) }?.id
            : nil

        let nextPrimaryRowID: Int? = {
            guard activeLoopRowID == nil else { return nil }
            switch primaryLocation {
            case .phIINewCampus:
                return compiledRows.first { $0.phIITime != nil && !$0.isPhIIPast(at: currentSecondsFromMidnight) }?.id
            case .phIParkingLot:
                return compiledRows.first { $0.phITime != nil && !$0.isPhIPast(at: currentSecondsFromMidnight) }?.id
            }
        }()

        return compiledRows.map { row in
            let isPhIIPast = row.isPhIIPast(at: currentSecondsFromMidnight)
            let isPhIPast = row.isPhIPast(at: currentSecondsFromMidnight)

            let status: TimetableRowStatus
            if row.id == activeLoopRowID {
                status = .activeLoop
            } else if row.id == nextPrimaryRowID {
                status = .nextPrimary
            } else if isPhIIPast && isPhIPast {
                status = .past
            } else {
                status = .upcoming
            }

            return TimetableRow(
                id: row.id,
                phIITime: row.phIITime,
                phITime: row.phITime,
                isPhIReturnImmediately: row.isPhIReturnImmediately,
                isPhIIPast: isPhIIPast,
                isPhIPast: isPhIPast,
                status: status
            )
        }
    }

    static func remainingRunCount(in rows: [TimetableRow], for location: Location) -> Int {
        rows.reduce(into: 0) { count, row in
            switch location {
            case .phIINewCampus:
                if row.phIITime != nil && !row.isPhIIPast { count += 1 }
            case .phIParkingLot:
                if (row.phITime != nil || row.isPhIReturnImmediately) && !row.isPhIPast { count += 1 }
            }
        }
    }

    static func remainingRunCount(
        for location: Location,
        dayType: DayType,
        currentSecondsFromMidnight: Int
    ) -> Int {
        compiled(dayType).timetableRows.reduce(into: 0) { count, row in
            switch location {
            case .phIINewCampus:
                if row.phIITime != nil && !row.isPhIIPast(at: currentSecondsFromMidnight) {
                    count += 1
                }
            case .phIParkingLot:
                if (row.phITime != nil || row.isPhIReturnImmediately) && !row.isPhIPast(at: currentSecondsFromMidnight) {
                    count += 1
                }
            }
        }
    }
}

public enum CountdownFormatter {
    /// Widgets refresh on minute timelines. Round up instead of displaying stale
    /// seconds or claiming a bus is due before its departure. At most six glyphs
    /// for a day's wait: 59m, 1h45m, 10h02m. `h` distinguishes a duration from 10:02.
    public static func widgetString(forSeconds seconds: Int) -> String {
        if seconds <= 0 { return BusScheduleStrings.now }
        if seconds < 60 { return "<1m" }
        let totalMinutes = widgetMinutes(forSeconds: seconds)
        if totalMinutes < 60 { return "\(totalMinutes)m" }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return minutes == 0 ? "\(hours)h" : "\(hours)h\(twoDigits(minutes))m"
    }

    public static func widgetMinutes(forSeconds seconds: Int) -> Int {
        guard seconds > 0 else { return 0 }
        return seconds / 60 + (seconds % 60 == 0 ? 0 : 1)
    }

    public static func string(forSeconds seconds: Int) -> String {
        if seconds <= 0 { return BusScheduleStrings.now }
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 {
            if seconds <= 5 * 60 {
                return minutesSeconds(minutes, seconds % 60)
            }
            return "\(minutes)m"
        }
        return hoursMinutes(minutes / 60, minutes % 60)
    }

    /// Detailed app countdown: `"0m 42s"` / `"27m 15s"` under 1 hour, `"1h"` / `"1h 30m"` above 1 hour.
    public static func detailedString(forSeconds seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        if clamped < 3600 {
            return minutesSeconds(minutes, clamped % 60)
        }
        return hoursMinutes(hours, minutes)
    }

    /// Relative offset from `baseTime` (`"HH:mm"`) to `targetTime` (`"HH:mm"`), e.g. `"+30m"`.
    public static func relativeMinutesString(from baseTime: String, to targetTime: String) -> String {
        guard let baseSeconds = Schedule.secondsFromTimeString(baseTime),
              let targetSeconds = Schedule.secondsFromTimeString(targetTime) else {
            return ""
        }
        return "+\(max(0, (targetSeconds - baseSeconds) / 60))m"
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }

    private static func minutesSeconds(_ minutes: Int, _ seconds: Int) -> String {
        "\(minutes)m \(twoDigits(seconds))s"
    }

    private static func hoursMinutes(_ hours: Int, _ minutes: Int) -> String {
        minutes == 0 ? "\(hours)h" : "\(hours)h \(minutes)m"
    }
}

