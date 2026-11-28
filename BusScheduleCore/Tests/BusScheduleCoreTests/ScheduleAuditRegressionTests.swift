import Foundation
import Testing
import WidgetKit
@testable import BusScheduleCore

@Suite("Deep schedule audit regressions")
struct ScheduleAuditRegressionTests {
    private var campusCalendar: Calendar {
        Schedule.campusCalendar
    }

    private func campusDate(
        year: Int = 2026,
        month: Int = 5,
        day: Int,
        hour: Int = 0,
        minute: Int = 0,
        second: Int = 0,
        nanosecond: Int = 0,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> Date {
        try #require(campusCalendar.date(from: DateComponents(
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            second: second,
            nanosecond: nanosecond
        )), sourceLocation: sourceLocation)
    }

    private func seconds(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Int {
        ((hour * 60) + minute) * 60 + second
    }

    // MARK: - Midnight, Weekday/Weekend, Leap-Year, and Year-End Rollovers

    @Test("Campus day transitions handle Fri->Sat->Sun->Mon, leap days, and year end")
    func campusMidnightAndCalendarRollovers() throws {
        // 2026-05-08 is Friday -> 09 Sat -> 10 Sun -> 11 Mon
        let friLast = try campusDate(day: 8, hour: 23, minute: 59, second: 59)
        let satStart = try campusDate(day: 9, hour: 0, minute: 0, second: 0)
        let satLast = try campusDate(day: 9, hour: 23, minute: 59, second: 59)
        let sunStart = try campusDate(day: 10, hour: 0, minute: 0, second: 0)
        let sunLast = try campusDate(day: 10, hour: 23, minute: 59, second: 59)
        let monStart = try campusDate(day: 11, hour: 0, minute: 0, second: 0)

        #expect(DayType.automatic(for: friLast) == .weekday)
        #expect(DayType.automatic(for: satStart) == .saturday)
        #expect(DayType.automatic(for: satLast) == .saturday)
        #expect(DayType.automatic(for: sunStart) == .sundayOrHoliday)
        #expect(DayType.automatic(for: sunLast) == .sundayOrHoliday)
        #expect(DayType.automatic(for: monStart) == .weekday)

        #expect(SharedStore.nextStartOfDay(after: friLast) == satStart)
        #expect(SharedStore.nextStartOfDay(after: satStart) == sunStart)
        #expect(SharedStore.nextStartOfDay(after: sunLast) == monStart)

        // Leap year 2028-02-28 (Mon) -> 2028-02-29 (Tue) -> 2028-03-01 (Wed)
        let feb28 = try campusDate(year: 2028, month: 2, day: 28, hour: 23, minute: 59, second: 59)
        let feb29 = try campusDate(year: 2028, month: 2, day: 29, hour: 0, minute: 0, second: 0)
        let mar01 = try campusDate(year: 2028, month: 3, day: 1, hour: 0, minute: 0, second: 0)
        #expect(SharedStore.nextStartOfDay(after: feb28) == feb29)
        #expect(SharedStore.nextStartOfDay(after: feb29) == mar01)

        // Year-end 2026-12-31 (Thu) -> 2027-01-01 (Fri)
        let dec31 = try campusDate(year: 2026, month: 12, day: 31, hour: 23, minute: 59, second: 59)
        let jan01 = try campusDate(year: 2027, month: 1, day: 1, hour: 0, minute: 0, second: 0)
        #expect(SharedStore.nextStartOfDay(after: dec31) == jan01)
    }

    @Test("Override set at midnight, midday, or 23:59:59 expires at exact next campus midnight")
    func overrideExpirationBoundaries() throws {
        let suiteName = "BusScheduleAuditOverride.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = PreferenceStore(defaults: defaults)
        let dayStart = try campusDate(day: 8, hour: 0, minute: 0, second: 0)
        let midday = try campusDate(day: 8, hour: 12, minute: 30, second: 0)
        let lastSecond = try campusDate(day: 8, hour: 23, minute: 59, second: 59)
        let nextMidnight = try campusDate(day: 9, hour: 0, minute: 0, second: 0)

        for sourceDate in [dayStart, midday, lastSecond] {
            let expiry = SharedStore.nextStartOfDay(after: sourceDate).timeIntervalSince1970
            #expect(expiry == nextMidnight.timeIntervalSince1970)
            store.applyOverride("saturday", revision: 1, source: "phone", expiresAt: expiry)
            #expect(store.readOverride(for: nextMidnight.addingTimeInterval(-0.001)) == .saturday)
            #expect(store.readOverride(for: nextMidnight) == nil)
        }
    }

    // MARK: - Boundary Conditions & Input Validation

    @Test("First, last, loop, Saturday blank row, and late-night opposite-route boundaries")
    func departureAndTimetableBoundaries() throws {
        // Weekday Phase II first = 07:30, last = 22:10
        if case let .scheduled(t, s) = Schedule.nextDepartureState(
            for: .phIINewCampus, dayType: .weekday, currentSecondsFromMidnight: seconds(7, 29, 59)
        ) {
            #expect(t == "07:30" && s == seconds(7, 30))
        } else { Issue.record("Expected 07:30 before first bus") }

        if case let .scheduled(t, s) = Schedule.nextDepartureState(
            for: .phIINewCampus, dayType: .weekday, currentSecondsFromMidnight: seconds(7, 30, 0)
        ) {
            #expect(t == "07:40" && s == seconds(7, 40))
        } else { Issue.record("Expected 07:40 at exact 07:30") }

        // Saturday row 3 has PhII = 08:20, PhI = "" (blank cell)
        if case let .scheduled(t, _) = Schedule.nextDepartureState(
            for: .phIParkingLot, dayType: .saturday, currentSecondsFromMidnight: seconds(8, 10, 0)
        ) {
            #expect(t == "08:30")
        } else { Issue.record("Expected Phase I Saturday 08:10 to skip blank 08:20 row") }

        // Weekday at 22:15: Phase II ended (last 22:10), Phase I still has 22:30
        #expect(Schedule.remainingRunCount(for: .phIINewCampus, dayType: .weekday, currentSecondsFromMidnight: seconds(22, 15)) == 0)
        #expect(Schedule.remainingRunCount(for: .phIParkingLot, dayType: .weekday, currentSecondsFromMidnight: seconds(22, 15)) == 1)
        let rows2215 = Schedule.timetableRows(for: .phIINewCampus, dayType: .weekday, currentSecondsFromMidnight: seconds(22, 15))
        #expect(rows2215.last?.isPhIIPast == true)
        #expect(rows2215.last?.isPhIPast == false)
        #expect(rows2215.last?.status == .upcoming)
        #expect(Schedule.remainingRunCount(in: rows2215, for: .phIINewCampus) == 0)
        #expect(Schedule.remainingRunCount(in: rows2215, for: .phIParkingLot) == 1)

        // Upcoming limit <= 0 must return [] without trapping
        #expect(Schedule.upcomingDepartures(for: .phIINewCampus, dayType: .weekday, currentSecondsFromMidnight: seconds(8, 0), limit: 0).isEmpty)
        #expect(Schedule.upcomingDepartures(for: .phIINewCampus, dayType: .weekday, currentSecondsFromMidnight: seconds(8, 0), limit: -1).isEmpty)
        #expect(Schedule.upcomingDepartures(for: .phIINewCampus, dayType: .weekday, currentSecondsFromMidnight: seconds(8, 0), limit: -100).isEmpty)

        // Strict HH:mm parsing rejects leading/trailing colons, signs, single digits, non-ASCII digits
        for malformed in [
            ":08:30:", "08::30", "+08:+30", "-00:-00", "8:5", "08:5", "8:05",
            "٠٨:٣٠", "24:00", "08:60", " 08:30", "08:30 ", "08:30:00", ""
        ] {
            #expect(Schedule.secondsFromTimeString(malformed) == nil, "Should reject '\(malformed)'")
        }

        // waitProgressFraction fallback window before first bus vs default 0
        #expect(Schedule.waitProgressFraction(
            for: .phIINewCampus, dayType: .weekday, currentSecondsFromMidnight: seconds(7, 15)
        ) == 0)
        let fallback = Schedule.waitProgressFraction(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(7, 15),
            beforeFirstFallbackWindowSeconds: 1800
        )
        #expect(abs(fallback - 0.5) < 0.0001)
    }

    // MARK: - UTC+8 vs Device Timezone, Non-Gregorian Calendars, & DST

    @Test("Default APIs resolve to UTC+8 campus time regardless of source timezone or calendar")
    func campusTimeZoneMatchesAcrossGlobalTimeZones() throws {
        // 2026-05-08 22:05:00+08:00 (Friday night in Zhuhai)
        let instant = try campusDate(day: 8, hour: 22, minute: 5, second: 0)

        let entry = ShuttleEntry(date: instant, primaryRoute: .phIINewCampus, dayType: .weekday, isManualOverride: false)
        #expect(entry.currentSecondsFromMidnight == seconds(22, 5, 0))
        if case let .scheduled(time, _) = entry.nextDepartureState(for: .phIINewCampus) {
            #expect(time == "22:10")
        } else {
            Issue.record("Expected 22:10 departure in UTC+8 regardless of host TZ")
        }
        #expect(DayType.automatic(for: instant) == .weekday)

        // Next morning 2026-05-09 00:05:00+08:00 (still Friday in New York / UTC!)
        let satCampusEarly = try campusDate(day: 9, hour: 0, minute: 5, second: 0)
        #expect(DayType.automatic(for: satCampusEarly) == .saturday)
        #expect(Schedule.secondsFromMidnight(for: satCampusEarly) == seconds(0, 5, 0))
        #expect(SharedStore.nextStartOfDay(after: instant) == (try campusDate(day: 9, hour: 0, minute: 0, second: 0)))

        // Reminder choices on default calendar pick 22:10+08:00 even if constructed from another TZ
        let nyInstant = try #require(TimeZone(identifier: "America/New_York").flatMap { tz in
            var ny = Calendar(identifier: .gregorian)
            ny.timeZone = tz
            // 2026-05-08 10:00:00 EDT == 2026-05-08 22:00:00 UTC+8
            return ny.date(from: DateComponents(year: 2026, month: 5, day: 8, hour: 10, minute: 0, second: 0))
        })
        let choices = Schedule.reminderChoices(for: .phIINewCampus, dayType: .weekday, referenceDate: nyInstant)
        #expect(choices.first?.departureTime == "22:10")
        #expect(choices.first?.departureDate == (try campusDate(day: 8, hour: 22, minute: 10, second: 0)))
        #expect(choices.first?.isAvailable == true)

        // Non-Gregorian calendar instants still produce identical UTC+8 components via campusCalendar
        for identifier: Calendar.Identifier in [.buddhist, .japanese, .chinese] {
            var alt = Calendar(identifier: identifier)
            alt.timeZone = TimeZone(identifier: "America/Los_Angeles")!
            let altDate = Date(timeIntervalSince1970: instant.timeIntervalSince1970)
            #expect(Schedule.secondsFromMidnight(for: altDate) == seconds(22, 5, 0))
            #expect(DayType.automatic(for: altDate) == .weekday)
            _ = alt
        }

        // Check fractional/extreme offset conversions produce the same UTC+8 instant
        for tzID in [
            "UTC", "America/New_York", "Asia/Tokyo", "Asia/Kolkata",
            "Asia/Kathmandu", "Pacific/Honolulu", "Pacific/Kiritimati"
        ] {
            let tz = try #require(TimeZone(identifier: tzID))
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = tz
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: satCampusEarly)
            let roundTripped = try #require(cal.date(from: comps))
            #expect(DayType.automatic(for: roundTripped) == .saturday)
            #expect(Schedule.secondsFromMidnight(for: roundTripped) == seconds(0, 5, 0))
        }
    }

    @Test("Explicit DST spring-forward and fall-back calendars keep gauge and refresh monotonic")
    func explicitDSTCalendarSafety() throws {
        var ny = Calendar(identifier: .gregorian)
        ny.timeZone = try #require(TimeZone(identifier: "America/New_York"))

        // Spring forward: 2026-03-08 (Sunday); Fall back: 2026-11-01 (Sunday)
        for (month, day) in [(3, 8), (11, 1)] {
            for hour in [0, 1, 7, 8, 22, 23] {
                guard let date = ny.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: 45)) else {
                    continue
                }
                let state = Schedule.circularComplicationState(for: .phIINewCampus, dayType: .sundayOrHoliday, at: date, calendar: ny)
                if case let .scheduled(_, departureDate, gaugeStartDate) = state {
                    #expect(departureDate > date)
                    if let gaugeStartDate {
                        #expect(gaugeStartDate < departureDate)
                    }
                }
                if let refresh = Schedule.nextInterestingRefreshDate(for: .phIINewCampus, dayType: .sundayOrHoliday, after: date, calendar: ny) {
                    #expect(refresh > date)
                }
                let entry = ShuttleEntry(date: date, primaryRoute: .phIINewCampus, dayType: .sundayOrHoliday, isManualOverride: false, calendar: ny)
                #expect(entry.currentSecondsFromMidnight == Schedule.secondsFromMidnight(for: date, calendar: ny))
            }
        }
    }

    // MARK: - Exhaustive 24-Hour Cross-Component Consistency & Sub-Second Invariants

    @Test("All schedule queries agree across every minute and transition second of every day type", arguments: DayType.allCases)
    func exhaustiveCrossComponentConsistency(dayType: DayType) throws {
        let dayNumber: Int = switch dayType {
        case .weekday: 7         // Thursday
        case .saturday: 9        // Saturday
        case .sundayOrHoliday: 10 // Sunday
        }

        for location in [Location.phIINewCampus, .phIParkingLot] {
            var probeSeconds: Set<Int> = Set((0..<1440).map { $0 * 60 })
            let rows = Schedule.getCurrentSchedule(dayType)
            for row in rows {
                if let s = Schedule.secondsFromTimeString(row.phII) {
                    probeSeconds.insert(max(0, s - 1))
                    probeSeconds.insert(s)
                    probeSeconds.insert(min(86399, s + 1))
                }
                if let s = Schedule.secondsFromTimeString(row.phI) {
                    probeSeconds.insert(max(0, s - 1))
                    probeSeconds.insert(s)
                    probeSeconds.insert(min(86399, s + 1))
                }
            }

            let sortedProbes = probeSeconds.sorted()
            for currentSeconds in sortedProbes {
                let h = currentSeconds / 3600
                let m = (currentSeconds % 3600) / 60
                let s = currentSeconds % 60
                let date = try campusDate(day: dayNumber, hour: h, minute: m, second: s)

                let state = Schedule.nextDepartureState(for: location, dayType: dayType, currentSecondsFromMidnight: currentSeconds)
                let circular = Schedule.circularComplicationState(for: location, dayType: dayType, at: date)
                let timetable = Schedule.timetableRows(for: location, dayType: dayType, currentSecondsFromMidnight: currentSeconds)
                let remainingRuns = Schedule.remainingRunCount(for: location, dayType: dayType, currentSecondsFromMidnight: currentSeconds)
                let remainingFromRows = Schedule.remainingRunCount(in: timetable, for: location)
                let upcoming = Schedule.upcomingDepartures(for: location, dayType: dayType, currentSecondsFromMidnight: currentSeconds, limit: 3)
                let deadline = Schedule.returnImmediatelyDeadline(dayType: dayType, currentSecondsFromMidnight: currentSeconds)
                let progress = Schedule.waitProgressFraction(for: location, dayType: dayType, currentSecondsFromMidnight: currentSeconds)
                let choices = Schedule.reminderChoices(for: location, dayType: dayType, referenceDate: date)

                #expect(remainingRuns == remainingFromRows)
                #expect(progress >= 0 && progress <= 1)

                switch state {
                case let .scheduled(time, depSeconds):
                    #expect(depSeconds > currentSeconds)
                    #expect(deadline == nil || location == .phIINewCampus)
                    if let firstUpcoming = upcoming.first {
                        let firstUpcomingSeconds = try #require(Schedule.secondsFromTimeString(firstUpcoming))
                        #expect(firstUpcomingSeconds > depSeconds)
                    }
                    #expect(choices.allSatisfy { $0.departureTime == time && $0.departureDate != nil })
                    switch circular {
                    case let .scheduled(cTime, cDate, gaugeStart):
                        #expect(cTime == time)
                        #expect(cDate > date)
                        if let gaugeStart { #expect(gaugeStart < cDate) }
                    case let .beforeFirstDeparture(cTime, cDate):
                        #expect(cTime == time)
                        #expect(cDate > date)
                    default:
                        Issue.record("Circular state disagreed with scheduled at \(h):\(m):\(s)")
                    }

                    let activeLoopRows = timetable.filter { $0.status == .activeLoop }
                    let nextPrimaryRows = timetable.filter { $0.status == .nextPrimary }
                    #expect(activeLoopRows.isEmpty)
                    #expect(nextPrimaryRows.count == 1)
                    #expect(nextPrimaryRows.first.map { location == .phIINewCampus ? $0.phIITime : $0.phITime } == time)
                    #expect(remainingRuns >= 1 + upcoming.count)

                case .returnImmediately:
                    #expect(location == .phIParkingLot)
                    #expect(deadline != nil)
                    #expect(progress == 0)
                    #expect(choices.allSatisfy { !$0.isAvailable && $0.departureDate == nil })
                    guard case .returnImmediately = circular else {
                        Issue.record("Circular state disagreed with returnImmediately")
                        return
                    }
                    let activeLoopRows = timetable.filter { $0.status == .activeLoop }
                    let nextPrimaryRows = timetable.filter { $0.status == .nextPrimary }
                    #expect(activeLoopRows.count == 1)
                    #expect(nextPrimaryRows.isEmpty)
                    #expect(remainingRuns >= 1)

                case .noMoreBuses:
                    #expect(upcoming.isEmpty)
                    #expect(progress == 0)
                    #expect(choices.allSatisfy { !$0.isAvailable && $0.departureDate == nil })
                    guard case .noMoreBuses = circular else {
                        Issue.record("Circular state disagreed with noMoreBuses")
                        return
                    }
                    #expect(remainingRuns == 0)
                    #expect(timetable.allSatisfy { $0.status != .activeLoop && $0.status != .nextPrimary })
                }
            }
        }
    }

    @Test("Sub-second countdown rounding matches across Circular and all other widget surfaces")
    func subSecondCountdownConsistency() throws {
        // Next weekday PhII bus after 08:09 is 08:10:00
        let departure = try campusDate(day: 7, hour: 8, minute: 10, second: 0)

        let justAfterMinute = try campusDate(day: 7, hour: 8, minute: 9, second: 0, nanosecond: 500_000_000) // 59.5s left -> ceil 60s -> "1m"
        let beforeLastSecond = try campusDate(day: 7, hour: 8, minute: 9, second: 59, nanosecond: 900_000_000) // 0.1s left -> ceil 1s -> "<1m"

        for sample in [justAfterMinute, beforeLastSecond] {
            let entry = ShuttleEntry(date: sample, primaryRoute: .phIINewCampus, dayType: .weekday, isManualOverride: false)
            guard case let .scheduled(_, depSeconds) = entry.nextDepartureState(for: .phIINewCampus) else {
                Issue.record("Expected scheduled 08:10 departure")
                return
            }
            let bySeconds = Schedule.secondsRemaining(until: depSeconds, from: entry.currentSecondsFromMidnight)
            let byDate = Schedule.secondsRemaining(until: departure, from: sample)
            #expect(bySeconds == byDate)
            #expect(CountdownFormatter.widgetString(forSeconds: byDate) != BusScheduleStrings.now)
        }

        #expect(CountdownFormatter.widgetString(forSeconds: Schedule.secondsRemaining(until: departure, from: justAfterMinute)) == "1m")
        #expect(CountdownFormatter.widgetString(forSeconds: Schedule.secondsRemaining(until: departure, from: beforeLastSecond)) == "<1m")
        #expect(Schedule.secondsRemaining(until: departure, from: departure) == 0)
    }

    // MARK: - Timeline Boundaries & Full 24-Hour Simulation

    @Test("Home widget timeline includes exact 4-hour end boundary including midnight rollover")
    func homeTimelineIncludesEndBoundaryAndMidnight() throws {
        // Exact whole-minute start at 08:10:00 -> must include 12:10:00
        let exactStart = try campusDate(day: 8, hour: 8, minute: 10, second: 0)
        let exactTimeline = ShuttleProvider.makeTimeline(
            from: exactStart,
            primaryRoute: .phIINewCampus
        ) { _ in (.weekday, false) }
        #expect(exactTimeline.entries.count == 241)
        #expect(exactTimeline.entries.last?.date == exactStart.addingTimeInterval(4 * 3600))

        // Start at 20:00:00 Friday with manual override -> must include 00:00:00 Saturday with override expired
        let eightPM = try campusDate(day: 8, hour: 20, minute: 0, second: 0)
        let midnight = try campusDate(day: 9, hour: 0, minute: 0, second: 0)
        let midnightTimeline = ShuttleProvider.makeTimeline(
            from: eightPM,
            primaryRoute: .phIINewCampus
        ) { date in
            date < midnight ? (.sundayOrHoliday, true) : (DayType.automatic(for: date), false)
        }
        let endEntry = try #require(midnightTimeline.entries.last)
        #expect(endEntry.date == midnight)
        #expect(endEntry.dayType == .saturday)
        #expect(!endEntry.isManualOverride)

        // Start at 23:59:59.5 -> entry 1 lands on exact 00:00:00
        let halfSecondBeforeMidnight = midnight.addingTimeInterval(-0.5)
        let rolloverTimeline = ShuttleProvider.makeTimeline(
            from: halfSecondBeforeMidnight,
            primaryRoute: .phIINewCampus
        ) { date in
            (DayType.automatic(for: date), false)
        }
        #expect(rolloverTimeline.entries[0].dayType == .weekday)
        #expect(rolloverTimeline.entries[1].date == midnight)
        #expect(rolloverTimeline.entries[1].dayType == .saturday)
    }

    @Test("Stitched 24-hour complication timelines hit every service transition without stale intervals", arguments: DayType.allCases)
    func stitched24HourComplicationSimulation(dayType: DayType) throws {
        let dayNumber: Int = switch dayType {
        case .weekday: 7
        case .saturday: 9
        case .sundayOrHoliday: 10
        }
        let dayStart = try campusDate(day: dayNumber, hour: 0, minute: 0, second: 0)
        let nextDayStart = try campusDate(day: dayNumber + 1, hour: 0, minute: 0, second: 0)

        for location in [Location.phIINewCampus, .phIParkingLot] {
            var allEntries: [ShuttleEntry] = []
            var cursor = dayStart
            var iterations = 0

            while cursor < nextDayStart, iterations < 40 {
                iterations += 1
                let timeline = ShuttleProvider.makeComplicationTimeline(
                    from: cursor,
                    primaryRoute: location,
                    calendar: campusCalendar
                ) { _ in (dayType, false) }

                #expect(!timeline.entries.isEmpty)
                for entry in timeline.entries {
                    if let previous = allEntries.last {
                        if entry.date == previous.date { continue }
                        #expect(entry.date > previous.date)
                    }
                    allEntries.append(entry)
                }

                guard let lastDate = timeline.entries.last?.date, lastDate > cursor else {
                    break
                }
                cursor = lastDate
            }

            // Verify every state-changing boundary (scheduled departures, loop starts/ends, and midnight)
            var expectedBoundaries: [Date] = Schedule.compiled(dayType)
                .departures(for: location)
                .compactMap { Schedule.date(atSecondsFromMidnight: $0.seconds, on: dayStart, calendar: campusCalendar) }
            if location == .phIParkingLot {
                for window in Schedule.compiled(dayType).returnImmediatelyWindows {
                    if let start = Schedule.date(atSecondsFromMidnight: window.startSeconds, on: dayStart, calendar: campusCalendar) {
                        expectedBoundaries.append(start)
                    }
                    if let end = Schedule.date(atSecondsFromMidnight: window.endSeconds, on: dayStart, calendar: campusCalendar) {
                        expectedBoundaries.append(end)
                    }
                }
            }

            let entryDates = Set(allEntries.map(\.date))
            for boundary in expectedBoundaries {
                #expect(entryDates.contains(boundary), "Missing complication transition at \(boundary) for \(location) \(dayType)")
            }
            #expect(entryDates.contains(nextDayStart))
        }
    }
}
