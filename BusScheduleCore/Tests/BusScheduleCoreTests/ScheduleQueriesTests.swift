import Testing
import Foundation
@testable import BusScheduleCore

@Suite("Schedule service start queries")
struct ScheduleQueriesTests {
    // Exercise the canonical campus calendar without inheriting host timezone/calendar settings.
    private var calendar: Calendar {
        Schedule.campusCalendar
    }

    private func seconds(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Int {
        ((hour * 60) + minute) * 60 + second
    }

    private func localDate(
        year: Int = 2026,
        month: Int = 5,
        day: Int,
        hour: Int = 12,
        minute: Int = 0,
        second: Int = 0,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> Date {
        try #require(calendar.date(from: DateComponents(
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            second: second
        )), sourceLocation: sourceLocation)
    }

    private func expectScheduled(
        _ state: NextDepartureState,
        time: String,
        seconds: Int,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        guard case let .scheduled(actualTime, actualSeconds) = state else {
            Issue.record("Expected scheduled departure", sourceLocation: sourceLocation)
            return
        }
        #expect(actualTime == time, sourceLocation: sourceLocation)
        #expect(actualSeconds == seconds, sourceLocation: sourceLocation)
    }

    @Test("Weekday Phase I service starts with the pickup loop")
    func weekdayPhaseIServiceStartUsesLoop() {
        #expect(
            Schedule.firstServiceStart(for: .phIParkingLot, dayType: .weekday) ==
                .returnImmediately(startTime: "07:30")
        )
    }

    @Test("Weekend Phase I service starts with a scheduled departure")
    func weekendPhaseIServiceStartUsesScheduledDeparture() {
        #expect(
            Schedule.firstServiceStart(for: .phIParkingLot, dayType: .saturday) ==
                .scheduled(time: "08:00")
        )
        #expect(
            Schedule.firstServiceStart(for: .phIParkingLot, dayType: .sundayOrHoliday) ==
                .scheduled(time: "08:00")
        )
    }

    @Test("Phase II service start remains the first scheduled departure")
    func phaseIIServiceStartUsesScheduledDeparture() {
        #expect(
            Schedule.firstServiceStart(for: .phIINewCampus, dayType: .weekday) ==
                .scheduled(time: "07:30")
        )
    }

    @Test("No-more-buses refresh re-resolves service at midnight")
    func noMoreBusesRefreshUsesMidnight() throws {
        let calendar = self.calendar
        let date = try #require(calendar.date(from: DateComponents(
            year: 2026,
            month: 5,
            day: 7,
            hour: 23,
            minute: 0
        )))

        let refreshDate = try #require(Schedule.nextInterestingRefreshDate(
            for: .phIParkingLot,
            dayType: .weekday,
            after: date
        ))

        let refreshComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: refreshDate)
        #expect(refreshComponents.year == 2026)
        #expect(refreshComponents.month == 5)
        #expect(refreshComponents.day == 8)
        #expect(refreshComponents.hour == 0)
        #expect(refreshComponents.minute == 0)
    }

    @Test("Circular refresh drops from 1H+ into minute mode at the hour boundary")
    func circularRefreshDropsIntoMinuteModeAtOneHourBoundary() throws {
        let calendar = self.calendar
        let date = try #require(calendar.date(from: DateComponents(
            year: 2026,
            month: 5,
            day: 7,
            hour: 6,
            minute: 0,
            second: 0
        )))

        let refreshDate = try #require(Schedule.nextInterestingRefreshDate(
            for: .phIINewCampus,
            dayType: .weekday,
            after: date
        ))

        let refreshComponents = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: refreshDate)
        #expect(refreshComponents.year == 2026)
        #expect(refreshComponents.month == 5)
        #expect(refreshComponents.day == 7)
        #expect(refreshComponents.hour == 6)
        #expect(refreshComponents.minute == 1)
        #expect(refreshComponents.second == 0)
    }

    @Test("Wait progress uses the actual gap between previous and next departures")
    func waitProgressUsesActualDepartureGap() {
        let progress = Schedule.waitProgressFraction(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: 9 * 3600
        )

        #expect(progress == 0.5)
    }

    @Test("Next departure excludes the current exact departure")
    func nextDepartureExcludesCurrentExactDeparture() {
        let beforeFirst = Schedule.nextDepartureState(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(7, 29, 59)
        )
        expectScheduled(beforeFirst, time: "07:30", seconds: seconds(7, 30))

        let exactlyAtFirst = Schedule.nextDepartureState(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(7, 30)
        )
        expectScheduled(exactlyAtFirst, time: "07:40", seconds: seconds(7, 40))
    }

    @Test("Next departure recognizes Return Immediately interval boundaries")
    func nextDepartureRecognizesReturnImmediatelyBoundaries() {
        let duringLoop = Schedule.nextDepartureState(
            for: .phIParkingLot,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(8, 49, 59)
        )
        guard case .returnImmediately = duringLoop else {
            Issue.record("Expected Return Immediately before the loop boundary")
            return
        }

        let afterLoop = Schedule.nextDepartureState(
            for: .phIParkingLot,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(8, 50)
        )
        expectScheduled(afterLoop, time: "09:00", seconds: seconds(9, 0))
    }

    @Test("Return Immediately deadline returns the end of the full continuous loop block")
    func returnImmediatelyDeadlineCoversEntireContinuousBlock() {
        // Morning continuous block: 07:30 through 08:50 (across 7 consecutive loop rows)
        for current in [
            seconds(7, 30),
            seconds(7, 55),
            seconds(8, 12, 18),
            seconds(8, 35),
            seconds(8, 49, 59)
        ] {
            #expect(
                Schedule.returnImmediatelyDeadline(
                    dayType: .weekday,
                    currentSecondsFromMidnight: current
                ) == "08:50"
            )
        }
        #expect(Schedule.returnImmediatelyDeadline(dayType: .weekday, currentSecondsFromMidnight: seconds(7, 29, 59)) == nil)
        #expect(Schedule.returnImmediatelyDeadline(dayType: .weekday, currentSecondsFromMidnight: seconds(8, 50)) == nil)

        // Midday continuous block: 13:40 through 14:10 (across 2 consecutive loop rows)
        for current in [seconds(13, 40), seconds(13, 45), seconds(13, 55), seconds(14, 9, 59)] {
            #expect(
                Schedule.returnImmediatelyDeadline(
                    dayType: .weekday,
                    currentSecondsFromMidnight: current
                ) == "14:10"
            )
        }
        #expect(Schedule.returnImmediatelyDeadline(dayType: .weekday, currentSecondsFromMidnight: seconds(13, 39, 59)) == nil)
        #expect(Schedule.returnImmediatelyDeadline(dayType: .weekday, currentSecondsFromMidnight: seconds(14, 10)) == nil)
    }

    @Test("Next departure reports no more buses after the final departure")
    func nextDepartureReportsNoMoreBusesAfterFinalDeparture() {
        let finalApproaching = Schedule.nextDepartureState(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(22, 9, 59)
        )
        expectScheduled(finalApproaching, time: "22:10", seconds: seconds(22, 10))

        let afterFinal = Schedule.nextDepartureState(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(22, 10)
        )
        guard case .noMoreBuses = afterFinal else {
            Issue.record("Expected no more buses after the final departure")
            return
        }
    }

    @Test("Upcoming departures skip the active next departure and honor limit")
    func upcomingDeparturesSkipNextAndHonorLimit() {
        #expect(Schedule.upcomingDepartures(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(8, 0),
            limit: 2
        ) == ["08:20", "08:30"])

        #expect(Schedule.upcomingDepartures(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(22, 0),
            limit: 3
        ) == [])

        #expect(Schedule.upcomingDepartures(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(21, 0),
            limit: 1
        ) == ["21:40"])
    }

    @Test("Time parsing rejects malformed or out-of-range values")
    func timeParsingRejectsMalformedValues() {
        #expect(Schedule.secondsFromTimeString("00:00") == 0)
        #expect(Schedule.secondsFromTimeString("23:59") == seconds(23, 59))
        #expect(Schedule.secondsFromTimeString("") == nil)
        #expect(Schedule.secondsFromTimeString("Return Immediately") == nil)
        #expect(Schedule.secondsFromTimeString("24:00") == nil)
        #expect(Schedule.secondsFromTimeString("08:60") == nil)
        #expect(Schedule.secondsFromTimeString("8") == nil)
    }

    @Test("Refresh date reaches Return Immediately deadline")
    func refreshDateReachesReturnImmediatelyDeadline() throws {
        let calendar = self.calendar
        for (hour, minute) in [(7, 35), (8, 12), (8, 45)] {
            let date = try #require(calendar.date(from: DateComponents(
                year: 2026,
                month: 5,
                day: 7,
                hour: hour,
                minute: minute,
                second: 0
            )))

            let refreshDate = try #require(Schedule.nextInterestingRefreshDate(
                for: .phIParkingLot,
                dayType: .weekday,
                after: date
            ))

            let components = calendar.dateComponents([.hour, .minute, .second], from: refreshDate)
            #expect(components.hour == 8)
            #expect(components.minute == 50)
            #expect(components.second == 0)
        }
    }

    @Test("Refresh date follows minute boundary below one hour")
    func refreshDateFollowsMinuteBoundaryBelowOneHour() throws {
        let calendar = self.calendar
        let date = try #require(calendar.date(from: DateComponents(
            year: 2026,
            month: 5,
            day: 7,
            hour: 6,
            minute: 55,
            second: 10
        )))

        let refreshDate = try #require(Schedule.nextInterestingRefreshDate(
            for: .phIINewCampus,
            dayType: .weekday,
            after: date
        ))

        let components = calendar.dateComponents([.hour, .minute, .second], from: refreshDate)
        #expect(components.hour == 6)
        #expect(components.minute == 56)
        #expect(components.second == 0)
    }

    @Test("Wait progress handles before-first, long-gap, and no-more-buses states")
    func waitProgressHandlesBoundaryStates() {
        #expect(Schedule.waitProgressFraction(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(7, 0)
        ) == 0)

        let fortyMinuteGapProgress = Schedule.waitProgressFraction(
            for: .phIINewCampus,
            dayType: .saturday,
            currentSecondsFromMidnight: seconds(19, 30)
        )
        #expect(abs(fortyMinuteGapProgress - 0.5) < 0.0001)

        #expect(Schedule.waitProgressFraction(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(23, 0)
        ) == 0)
    }

    @Test("Automatic day type follows local calendar weekday")
    func automaticDayTypeFollowsCalendarWeekday() throws {
        #expect(DayType.automatic(for: try localDate(day: 4)) == .weekday)
        #expect(DayType.automatic(for: try localDate(day: 9)) == .saturday)
        #expect(DayType.automatic(for: try localDate(day: 10)) == .sundayOrHoliday)
    }

    @Test("Override cycle skips the automatic day type")
    func overrideCycleSkipsAutomaticDayType() {
        #expect(DayType.nextOverrideInCycle(from: nil, currentAuto: .weekday) == .saturday)
        #expect(DayType.nextOverrideInCycle(from: .saturday, currentAuto: .weekday) == .sundayOrHoliday)
        #expect(DayType.nextOverrideInCycle(from: .sundayOrHoliday, currentAuto: .weekday) == nil)

        #expect(DayType.nextOverrideInCycle(from: nil, currentAuto: .saturday) == .weekday)
        #expect(DayType.nextOverrideInCycle(from: .weekday, currentAuto: .saturday) == .sundayOrHoliday)
        #expect(DayType.nextOverrideInCycle(from: .sundayOrHoliday, currentAuto: .saturday) == nil)

        #expect(DayType.nextOverrideInCycle(from: nil, currentAuto: .sundayOrHoliday) == .weekday)
        #expect(DayType.nextOverrideInCycle(from: .weekday, currentAuto: .sundayOrHoliday) == .saturday)
        #expect(DayType.nextOverrideInCycle(from: .saturday, currentAuto: .sundayOrHoliday) == nil)
    }

    @Test("Next service day uses automatic type after override expiration")
    func nextServiceDayUsesAutomaticTypeAfterOverrideExpiration() throws {
        let friday = try localDate(day: 8, hour: 23)

        let nextDay = Schedule.nextServiceDay(after: friday)
        #expect(nextDay.dayType == .saturday)

        let nextComponents = calendar.dateComponents([.year, .month, .day], from: nextDay.date)
        #expect(nextComponents.year == 2026)
        #expect(nextComponents.month == 5)
        #expect(nextComponents.day == 9)
    }

    @Test("Last departure returns final scheduled bus for weekday and weekend")
    func lastDepartureReturnsFinalScheduledBus() {
        #expect(Schedule.lastDeparture(for: .phIINewCampus, dayType: .weekday) == "22:10")
        #expect(Schedule.lastDeparture(for: .phIParkingLot, dayType: .weekday) == "22:30")
        #expect(Schedule.lastDeparture(for: .phIINewCampus, dayType: .saturday) == "22:40")
        #expect(Schedule.lastDeparture(for: .phIParkingLot, dayType: .sundayOrHoliday) == "23:00")
    }

    @Test("Countdown formatter covers immediate seconds minutes and hours")
    func countdownFormatterCoversDisplayModes() {
        #expect(CountdownFormatter.string(forSeconds: 0) == BusScheduleStrings.now)
        #expect(CountdownFormatter.string(forSeconds: -1) == BusScheduleStrings.now)
        #expect(CountdownFormatter.string(forSeconds: 45) == "45s")
        #expect(CountdownFormatter.string(forSeconds: 185) == "3m 05s")
        #expect(CountdownFormatter.string(forSeconds: 300) == "5m 00s")
        #expect(CountdownFormatter.string(forSeconds: 301) == "5m")
        #expect(CountdownFormatter.string(forSeconds: 720) == "12m")
        #expect(CountdownFormatter.string(forSeconds: 3600) == "1h")
        #expect(CountdownFormatter.string(forSeconds: 3660) == "1h 1m")
    }

    @Test("Widget urgency changes at three and five minute boundaries")
    func widgetUrgencyBoundaryValues() {
        #expect(WidgetUrgency.from(secondsRemaining: seconds(0, 3)) == .critical)
        #expect(WidgetUrgency.from(secondsRemaining: seconds(0, 3, 1)) == .warm)
        #expect(WidgetUrgency.from(secondsRemaining: seconds(0, 5)) == .warm)
        #expect(WidgetUrgency.from(secondsRemaining: seconds(0, 5, 1)) == .normal)
    }

    @Test("Reminder choices expose all default lead times for a scheduled bus")
    func reminderChoicesExposeDefaultLeadTimes() throws {
        let date = try localDate(day: 7, hour: 7, minute: 50)
        let choices = Schedule.reminderChoices(
            for: .phIINewCampus,
            dayType: .weekday,
            referenceDate: date
        )

        #expect(choices.map(\.leadMinutes) == [5, 10, 15])
        #expect(choices.allSatisfy { $0.isAvailable })
        #expect(choices.allSatisfy { $0.departureTime == "08:10" })

        let calendar = self.calendar
        let triggerComponents = try choices.map {
            calendar.dateComponents([.hour, .minute], from: try #require($0.triggerDate))
        }
        #expect(triggerComponents.map(\.hour) == [8, 8, 7])
        #expect(triggerComponents.map(\.minute) == [5, 0, 55])
    }

    @Test("Reminder choices disable lead times that cannot still fire")
    func reminderChoicesDisableTooLateLeadTimes() throws {
        let date = try localDate(day: 7, hour: 8, minute: 6, second: 0)
        let choices = Schedule.reminderChoices(
            for: .phIINewCampus,
            dayType: .weekday,
            referenceDate: date
        )

        #expect(choices.map(\.leadMinutes) == [5, 10, 15])
        #expect(choices.map(\.isAvailable) == [false, false, false])
        #expect(choices.allSatisfy { $0.departureTime == "08:10" })
        #expect(choices.allSatisfy { $0.departureDate != nil })
    }

    @Test("Reminder choices reject exact trigger boundary")
    func reminderChoicesRejectExactTriggerBoundary() throws {
        let date = try localDate(day: 7, hour: 8, minute: 0, second: 0)
        let choices = Schedule.reminderChoices(
            for: .phIINewCampus,
            dayType: .weekday,
            referenceDate: date,
            leadMinutes: [10]
        )

        #expect(choices.count == 1)
        #expect(choices[0].departureTime == "08:10")
        #expect(choices[0].triggerDate == nil)
        #expect(!choices[0].isAvailable)
    }

    @Test("Reminder choices are unavailable during loop and after service")
    func reminderChoicesUnavailableWhenNoScheduledNextBus() throws {
        let loopDate = try localDate(day: 7, hour: 8, minute: 45)
        let loopChoices = Schedule.reminderChoices(
            for: .phIParkingLot,
            dayType: .weekday,
            referenceDate: loopDate
        )
        #expect(loopChoices.allSatisfy { !$0.isAvailable })
        #expect(loopChoices.allSatisfy { $0.departureDate == nil })

        let afterServiceDate = try localDate(day: 7, hour: 23, minute: 0)
        let afterServiceChoices = Schedule.reminderChoices(
            for: .phIINewCampus,
            dayType: .weekday,
            referenceDate: afterServiceDate
        )
        #expect(afterServiceChoices.allSatisfy { !$0.isAvailable })
        #expect(afterServiceChoices.allSatisfy { $0.departureDate == nil })
    }

    @Test("Sync comparison uses revision first and device ID as tie breaker")
    func syncComparisonUsesRevisionAndDeviceTieBreaker() {
        #expect(SharedStore.compareIncoming(
            incomingRevision: 3,
            incomingSourceDeviceID: "a",
            localRevision: 2,
            localSourceDeviceID: "z"
        ) == 1)

        #expect(SharedStore.compareIncoming(
            incomingRevision: 2,
            incomingSourceDeviceID: "z",
            localRevision: 3,
            localSourceDeviceID: "a"
        ) == -1)

        #expect(SharedStore.compareIncoming(
            incomingRevision: 2,
            incomingSourceDeviceID: "watch",
            localRevision: 2,
            localSourceDeviceID: "phone"
        ) == 1)

        #expect(SharedStore.compareIncoming(
            incomingRevision: 2,
            incomingSourceDeviceID: "phone",
            localRevision: 2,
            localSourceDeviceID: "phone"
        ) == 0)
    }

    @Test("Sync helper normalizes blank device IDs and logical revisions")
    func syncHelpersNormalizeDeviceIDsAndRevisions() {
        #expect(SharedStore.normalizedSourceDeviceID(nil) == "unknown-device")
        #expect(SharedStore.normalizedSourceDeviceID("   ") == "unknown-device")
        #expect(SharedStore.normalizedSourceDeviceID(" phone ") == "phone")

        #expect(SharedStore.nextLogicalRevision(after: -10) == 1)
        #expect(SharedStore.nextLogicalRevision(after: 0) == 1)
        #expect(SharedStore.nextLogicalRevision(after: 4) == 5)
    }

    @Test("Next start of day is local midnight after the reference date")
    func nextStartOfDayUsesLocalMidnightAfterReferenceDate() throws {
        let calendar = self.calendar
        let date = try #require(calendar.date(from: DateComponents(
            year: 2026,
            month: 5,
            day: 7,
            hour: 23,
            minute: 30
        )))

        let nextStart = SharedStore.nextStartOfDay(after: date)
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: nextStart)
        #expect(components.year == 2026)
        #expect(components.month == 5)
        #expect(components.day == 8)
        #expect(components.hour == 0)
        #expect(components.minute == 0)
        #expect(components.second == 0)
    }

    @Test("ShuttleProvider timeline aligns entries to exact minute boundaries without post-departure lag")
    func shuttleProviderTimelineAlignsToExactMinutes() throws {
        let calendar = Schedule.campusCalendar
        let start = try localDate(day: 7, hour: 8, minute: 9, second: 37)
        let timeline = ShuttleProvider.makeTimeline(
            from: start,
            primaryRoute: .phIINewCampus
        ) { _ in
            (dayType: .weekday, isManualOverride: false)
        }

        let entries = timeline.entries
        #expect(entries.count == 241)
        #expect(entries.first?.date == start)

        // Entry 0 is 08:09:37 -> 08:10 bus is still upcoming (23s left)
        expectScheduled(
            entries[0].nextDepartureState(for: .phIINewCampus),
            time: "08:10",
            seconds: seconds(8, 10)
        )

        // Entry 1 must land on the exact 08:10:00 boundary -> immediately advances to 08:20
        let firstMinuteComponents = calendar.dateComponents([.hour, .minute, .second], from: entries[1].date)
        #expect(firstMinuteComponents.hour == 8)
        #expect(firstMinuteComponents.minute == 10)
        #expect(firstMinuteComponents.second == 0)
        expectScheduled(
            entries[1].nextDepartureState(for: .phIINewCampus),
            time: "08:20",
            seconds: seconds(8, 20)
        )

        // Every subsequent entry across the 4-hour window stays aligned to :00 seconds, 60s apart
        for index in 2..<entries.count {
            #expect(entries[index].date.timeIntervalSince(entries[index - 1].date) == 60)
            let second = calendar.component(.second, from: entries[index].date)
            #expect(second == 0)
        }
    }

    @Test("Localized string helpers format values cleanly without raw format specifiers")
    func localizedStringHelpersFormatCleanly() {
        let leadOption = BusScheduleStrings.reminderLeadOption(10)
        #expect(leadOption.contains("10"))
        #expect(!leadOption.contains("%"))

        let reminderSet = BusScheduleStrings.reminderSet(5)
        #expect(reminderSet.contains("5"))
        #expect(!reminderSet.contains("%"))

        let body = BusScheduleStrings.reminderNotificationBody(
            route: "Phase II → Phase I",
            departureTime: "08:10",
            leadMinutes: 10
        )
        #expect(body.contains("Phase II → Phase I"))
        #expect(body.contains("08:10"))
        #expect(body.contains("10"))
        #expect(!body.contains("%"))

        #expect(BusScheduleStrings.lastTodayWas("22:10").contains("22:10"))
        #expect(BusScheduleStrings.firstTomorrow("07:30").contains("07:30"))
        #expect(BusScheduleStrings.until("08:50").contains("08:50"))
        #expect(BusScheduleStrings.runsLeft(10).contains("10"))
        #expect(!BusScheduleStrings.runsLeft(10).contains("%"))
        #expect(BusScheduleStrings.totalRuns(36).contains("36"))
        #expect(!BusScheduleStrings.totalRuns(36).contains("%"))
    }

    @Test("Timetable rows highlight active loop, next departure, and past boundaries")
    func timetableRowsClassifyLoopNextAndPastRuns() {
        // At 08:12 on Weekday:
        // - Phase II next scheduled departure is 08:20 (id: 5)
        // - Phase I is inside the 08:10..<08:20 Return Immediately slot (id: 4)
        let phaseIIRows = Schedule.timetableRows(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(8, 12)
        )
        #expect(phaseIIRows.count == Schedule.weekday.count)
        #expect(phaseIIRows.filter(\.isHighlighted).map(\.id) == [5])
        #expect(phaseIIRows.first(where: { $0.id == 5 })?.status == .nextPrimary)
        // Row 4 (08:10 / Return Immediately until 08:20) has Phase II past, Phase I still active
        let row4ForPhaseII = phaseIIRows.first(where: { $0.id == 4 })
        #expect(row4ForPhaseII?.isPhIIPast == true)
        #expect(row4ForPhaseII?.isPhIPast == false)
        #expect(row4ForPhaseII?.status == .upcoming)

        let phaseIRows = Schedule.timetableRows(
            for: .phIParkingLot,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(8, 12)
        )
        #expect(phaseIRows.filter(\.isHighlighted).map(\.id) == [4])
        #expect(phaseIRows.first(where: { $0.id == 4 })?.status == .activeLoop)
        #expect(phaseIRows.first(where: { $0.id == 3 })?.status == .past)

        // Remaining run counts at 17:35 on Weekday (17:40 through 22:10 = 10 runs)
        #expect(Schedule.remainingRunCount(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(17, 35)
        ) == 10)

        // After 22:30 on Weekday, all rows are past and remaining count is 0
        let nightRows = Schedule.timetableRows(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(22, 35)
        )
        #expect(nightRows.allSatisfy { $0.status == .past })
        #expect(Schedule.remainingRunCount(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: seconds(22, 35)
        ) == 0)
    }

    @Test("Reminder choices reject zero or negative lead minutes")
    func reminderChoicesRejectNonPositiveLeadMinutes() throws {
        let date = try localDate(day: 6, hour: 8, minute: 0, second: 0)
        let choices = Schedule.reminderChoices(
            for: .phIINewCampus,
            dayType: .weekday,
            referenceDate: date,
            leadMinutes: [-5, 0, 5],
            calendar: calendar
        )
        #expect(choices.count == 3)
        #expect(choices[0].leadMinutes == -5 && !choices[0].isAvailable)
        #expect(choices[1].leadMinutes == 0 && !choices[1].isAvailable)
        #expect(choices[2].leadMinutes == 5 && choices[2].isAvailable)
    }

    @Test("Detailed countdown and relative minutes formatters handle boundaries cleanly")
    func detailedAndRelativeCountdownFormatters() {
        #expect(CountdownFormatter.detailedString(forSeconds: -10) == "0m 00s")
        #expect(CountdownFormatter.detailedString(forSeconds: 0) == "0m 00s")
        #expect(CountdownFormatter.detailedString(forSeconds: 65) == "1m 05s")
        #expect(CountdownFormatter.detailedString(forSeconds: 3599) == "59m 59s")
        #expect(CountdownFormatter.detailedString(forSeconds: 3600) == "1h")
        #expect(CountdownFormatter.detailedString(forSeconds: 5400) == "1h 30m")

        #expect(CountdownFormatter.relativeMinutesString(from: "08:10", to: "08:40") == "+30m")
        #expect(CountdownFormatter.relativeMinutesString(from: "08:40", to: "08:10") == "+0m")
        #expect(CountdownFormatter.relativeMinutesString(from: "invalid", to: "08:40").isEmpty)
        #expect(CountdownFormatter.relativeMinutesString(from: "08:10", to: "25:00").isEmpty)
    }

    @Test("Binary departure index handles empty, single, duplicate, and extreme boundaries identically to linear scan")
    func binarySearchHandlesEdgeCases() {
        // Empty array
        for probe in [-1, 0, 86_400] {
            #expect(Schedule.firstDepartureIndex(in: [], after: probe) == 0)
        }

        // Single element
        let single = [Schedule.ScheduledDeparture(time: "07:30", seconds: seconds(7, 30))]
        #expect(Schedule.firstDepartureIndex(in: single, after: seconds(7, 29, 59)) == 0)
        #expect(Schedule.firstDepartureIndex(in: single, after: seconds(7, 30)) == 1)
        #expect(Schedule.firstDepartureIndex(in: single, after: seconds(7, 30, 1)) == 1)

        // Duplicate timestamps — upper_bound skips all duplicates matching linear first/last semantics
        let duplicates = [
            Schedule.ScheduledDeparture(time: "08:00", seconds: seconds(8, 0)),
            Schedule.ScheduledDeparture(time: "09:00", seconds: seconds(9, 0)),
            Schedule.ScheduledDeparture(time: "09:00", seconds: seconds(9, 0)),
            Schedule.ScheduledDeparture(time: "10:00", seconds: seconds(10, 0)),
        ]
        for probe in [
            -10, 0,
            seconds(7, 59, 59), seconds(8, 0), seconds(8, 0, 1),
            seconds(8, 59, 59), seconds(9, 0), seconds(9, 0, 1),
            seconds(9, 59, 59), seconds(10, 0), seconds(10, 0, 1),
        ] {
            let binaryIdx = Schedule.firstDepartureIndex(in: duplicates, after: probe)
            let linearNext = duplicates.first { $0.seconds > probe }?.seconds
            let binaryNext = binaryIdx < duplicates.count ? duplicates[binaryIdx].seconds : nil
            #expect(binaryNext == linearNext)

            let linearPrev = duplicates.last { $0.seconds <= probe }?.seconds
            let binaryPrev = binaryIdx > 0 ? duplicates[binaryIdx - 1].seconds : nil
            #expect(binaryPrev == linearPrev)
        }

        // Overflow-safe large limit in upcomingDepartures
        let allAfterFirst = Schedule.upcomingDepartures(
            for: .phIINewCampus,
            dayType: .weekday,
            currentSecondsFromMidnight: 0,
            limit: Int.max
        )
        #expect(allAfterFirst.count == Schedule.weekday.count - 1)
        #expect(allAfterFirst.first == "07:40")
        #expect(allAfterFirst.last == "22:10")
    }

    @Test("Compiled schedules handle empty, trailing-loop, blank, and malformed rows safely")
    func compiledScheduleEdgeCases() {
        let empty = Schedule.compile([])
        #expect(empty.phIIDepartures.isEmpty)
        #expect(empty.phIDepartures.isEmpty)
        #expect(empty.returnImmediatelyWindows.isEmpty)
        #expect(empty.timetableRows.isEmpty)
        #expect(empty.firstServiceStart(for: .phIINewCampus) == nil)
        #expect(empty.firstServiceStart(for: .phIParkingLot) == nil)

        let synthetic = Schedule.compile([
            BusTime(id: 1, phII: "07:30", phI: ""),
            BusTime(id: 2, phII: "08:00", phI: BusScheduleStrings.returnImmediatelyToken),
        ])
        #expect(synthetic.firstServiceStart(for: .phIINewCampus) == .scheduled(time: "07:30"))
        #expect(synthetic.firstServiceStart(for: .phIParkingLot) == .returnImmediately(startTime: "08:00"))
        #expect(synthetic.returnImmediatelyWindows.isEmpty)
        #expect(synthetic.timetableRows.count == 2)
        #expect(synthetic.timetableRows[1].loopEndSeconds == nil)
        #expect(!synthetic.timetableRows[1].isLoopActive(at: seconds(8, 0)))
        #expect(synthetic.timetableRows[1].isPhIPast(at: seconds(8, 0)))
    }

    @Test("UTF-8 time parser matches all 1,440 valid HH:mm values and rejects subtle non-ASCII/boundary inputs")
    func timeParserExhaustiveAndUnicodeBoundaries() {
        for hour in 0..<24 {
            for minute in 0..<60 {
                let text = "\(hour < 10 ? "0" : "")\(hour):\(minute < 10 ? "0" : "")\(minute)"
                #expect(Schedule.secondsFromTimeString(text) == (hour * 60 + minute) * 60)
            }
        }

        for invalid in [
            "0\u{0301}8:30", "０８:３０", "/8:30", "0::30", "08-30", "08:3/", "08:3:", "é8:30", "一:3"
        ] {
            #expect(Schedule.secondsFromTimeString(invalid) == nil, "Expected nil for '\(invalid)'")
        }
    }
}

