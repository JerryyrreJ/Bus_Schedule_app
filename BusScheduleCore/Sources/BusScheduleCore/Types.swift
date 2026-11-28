//
//  Types.swift
//  BusScheduleCore
//
//  Core domain types shared across iPhone app, iPhone widget, watchOS app,
//  and watchOS complications. Schedule data is bundled — no remote fetch.
//

import Foundation

public enum Location: String, Sendable {
    case phIINewCampus
    case phIParkingLot
}

public enum DayType: String, CaseIterable, Sendable {
    case weekday
    case saturday
    case sundayOrHoliday
}

public struct BusTime: Identifiable, Sendable {
    public let id: Int
    public let phII: String
    public let phI: String

    public init(id: Int, phII: String, phI: String) {
        self.id = id
        self.phII = phII
        self.phI = phI
    }

    public func timeString(for location: Location) -> String {
        location == .phIINewCampus ? phII : phI
    }
}

public enum NextDepartureState: Sendable {
    case scheduled(time: String, departureSecondsFromMidnight: Int)
    case returnImmediately
    case noMoreBuses
}

public enum Schedule {
    /// BNBU shuttle schedules strictly follow China Standard Time (UTC+8, no DST).
    public static let campusTimeZone: TimeZone =
        TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3600)!

    public static let campusCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = campusTimeZone
        return calendar
    }()

    /// Fixed whole-second / whole-minute reference epoch for synchronized SwiftUI `TimelineView`s.
    public static let alignedTimelineEpoch = Date(timeIntervalSinceReferenceDate: 0)

    struct ScheduledDeparture: Sendable {
        let time: String
        let seconds: Int
    }

    struct ReturnImmediatelyWindow: Sendable {
        let startSeconds: Int
        let endTime: String
        let endSeconds: Int
    }

    struct CompiledTimetableRow: Sendable {
        let id: Int
        let phIITime: String?
        let phIISeconds: Int?
        let phITime: String?
        let phISeconds: Int?
        let isPhIReturnImmediately: Bool
        let loopEndSeconds: Int?

        func isPhIIPast(at currentSecondsFromMidnight: Int) -> Bool {
            phIISeconds.map { $0 <= currentSecondsFromMidnight } ?? true
        }

        func isPhIPast(at currentSecondsFromMidnight: Int) -> Bool {
            if isPhIReturnImmediately {
                guard let loopEndSeconds else { return true }
                return currentSecondsFromMidnight >= loopEndSeconds
            }
            guard let phISeconds else { return true }
            return phISeconds <= currentSecondsFromMidnight
        }

        func isLoopActive(at currentSecondsFromMidnight: Int) -> Bool {
            guard isPhIReturnImmediately,
                  let start = phIISeconds,
                  let end = loopEndSeconds else {
                return false
            }
            return currentSecondsFromMidnight >= start && currentSecondsFromMidnight < end
        }
    }

    struct CompiledDaySchedule: Sendable {
        let phIIDepartures: [ScheduledDeparture]
        let phIDepartures: [ScheduledDeparture]
        let returnImmediatelyWindows: [ReturnImmediatelyWindow]
        let timetableRows: [CompiledTimetableRow]
        let phIIFirstServiceStart: ServiceStart?
        let phIFirstServiceStart: ServiceStart?

        func departures(for location: Location) -> [ScheduledDeparture] {
            location == .phIINewCampus ? phIIDepartures : phIDepartures
        }

        func firstServiceStart(for location: Location) -> ServiceStart? {
            location == .phIINewCampus ? phIIFirstServiceStart : phIFirstServiceStart
        }
    }
    public static let weekday: [BusTime] = [
        BusTime(id: 1, phII: "07:30", phI: "Return Immediately"),
        BusTime(id: 2, phII: "07:40", phI: "Return Immediately"),
        BusTime(id: 3, phII: "07:50", phI: "Return Immediately"),
        BusTime(id: 4, phII: "08:10", phI: "Return Immediately"),
        BusTime(id: 5, phII: "08:20", phI: "Return Immediately"),
        BusTime(id: 6, phII: "08:30", phI: "Return Immediately"),
        BusTime(id: 7, phII: "08:40", phI: "Return Immediately"),
        BusTime(id: 8, phII: "08:50", phI: "09:00"),
        BusTime(id: 9, phII: "09:10", phI: "09:30"),
        BusTime(id: 10, phII: "09:40", phI: "10:00"),
        BusTime(id: 11, phII: "10:10", phI: "10:30"),
        BusTime(id: 12, phII: "10:40", phI: "11:00"),
        BusTime(id: 13, phII: "11:10", phI: "11:30"),
        BusTime(id: 14, phII: "11:40", phI: "12:00"),
        BusTime(id: 15, phII: "12:10", phI: "12:30"),
        BusTime(id: 16, phII: "12:40", phI: "13:00"),
        BusTime(id: 17, phII: "13:10", phI: "13:30"),
        BusTime(id: 18, phII: "13:40", phI: "Return Immediately"),
        BusTime(id: 19, phII: "13:50", phI: "Return Immediately"),
        BusTime(id: 20, phII: "14:10", phI: "14:30"),
        BusTime(id: 21, phII: "14:40", phI: "15:00"),
        BusTime(id: 22, phII: "15:10", phI: "15:30"),
        BusTime(id: 23, phII: "15:40", phI: "16:00"),
        BusTime(id: 24, phII: "16:10", phI: "16:30"),
        BusTime(id: 25, phII: "16:40", phI: "17:00"),
        BusTime(id: 26, phII: "17:10", phI: "17:30"),
        BusTime(id: 27, phII: "17:40", phI: "18:00"),
        BusTime(id: 28, phII: "18:10", phI: "18:30"),
        BusTime(id: 29, phII: "18:40", phI: "19:00"),
        BusTime(id: 30, phII: "19:10", phI: "19:30"),
        BusTime(id: 31, phII: "19:40", phI: "20:00"),
        BusTime(id: 32, phII: "20:10", phI: "20:30"),
        BusTime(id: 33, phII: "20:40", phI: "21:00"),
        BusTime(id: 34, phII: "21:10", phI: "21:30"),
        BusTime(id: 35, phII: "21:40", phI: "22:00"),
        BusTime(id: 36, phII: "22:10", phI: "22:30")
    ]

    public static let saturday: [BusTime] = [
        BusTime(id: 1, phII: "07:40", phI: "08:00"),
        BusTime(id: 2, phII: "08:10", phI: "08:30"),
        BusTime(id: 3, phII: "08:20", phI: ""),
        BusTime(id: 4, phII: "08:40", phI: "09:00"),
        BusTime(id: 5, phII: "09:10", phI: "09:30"),
        BusTime(id: 6, phII: "09:40", phI: "10:00"),
        BusTime(id: 7, phII: "10:10", phI: "10:30"),
        BusTime(id: 8, phII: "10:40", phI: "11:10"),
        BusTime(id: 9, phII: "11:20", phI: "11:30"),
        BusTime(id: 10, phII: "11:40", phI: "12:00"),
        BusTime(id: 11, phII: "12:10", phI: "12:30"),
        BusTime(id: 12, phII: "12:40", phI: "13:00"),
        BusTime(id: 13, phII: "13:10", phI: "13:30"),
        BusTime(id: 14, phII: "13:40", phI: "14:00"),
        BusTime(id: 15, phII: "14:10", phI: "14:30"),
        BusTime(id: 16, phII: "14:40", phI: "15:00"),
        BusTime(id: 17, phII: "15:10", phI: "15:30"),
        BusTime(id: 18, phII: "15:40", phI: "16:00"),
        BusTime(id: 19, phII: "16:10", phI: "16:30"),
        BusTime(id: 20, phII: "16:40", phI: "17:00"),
        BusTime(id: 21, phII: "17:10", phI: "17:30"),
        BusTime(id: 22, phII: "17:40", phI: "18:00"),
        BusTime(id: 23, phII: "18:10", phI: "18:30"),
        BusTime(id: 24, phII: "18:40", phI: "19:00"),
        BusTime(id: 25, phII: "19:10", phI: "19:40"),
        BusTime(id: 26, phII: "19:50", phI: "20:00"),
        BusTime(id: 27, phII: "20:10", phI: "20:30"),
        BusTime(id: 28, phII: "20:40", phI: "21:00"),
        BusTime(id: 29, phII: "21:10", phI: "21:30"),
        BusTime(id: 30, phII: "21:40", phI: "22:00"),
        BusTime(id: 31, phII: "22:10", phI: "22:30"),
        BusTime(id: 32, phII: "22:40", phI: "23:00")
    ]

    public static let sundayOrHoliday: [BusTime] = [
        BusTime(id: 1, phII: "07:40", phI: "08:00"),
        BusTime(id: 2, phII: "08:10", phI: "08:30"),
        BusTime(id: 3, phII: "08:40", phI: "09:00"),
        BusTime(id: 4, phII: "09:10", phI: "09:30"),
        BusTime(id: 5, phII: "09:40", phI: "10:00"),
        BusTime(id: 6, phII: "10:10", phI: "10:30"),
        BusTime(id: 7, phII: "10:40", phI: "11:10"),
        BusTime(id: 8, phII: "11:20", phI: "11:30"),
        BusTime(id: 9, phII: "11:40", phI: "12:00"),
        BusTime(id: 10, phII: "12:10", phI: "12:30"),
        BusTime(id: 11, phII: "12:40", phI: "13:00"),
        BusTime(id: 12, phII: "13:10", phI: "13:30"),
        BusTime(id: 13, phII: "13:40", phI: "14:00"),
        BusTime(id: 14, phII: "14:10", phI: "14:30"),
        BusTime(id: 15, phII: "14:40", phI: "15:00"),
        BusTime(id: 16, phII: "15:10", phI: "15:30"),
        BusTime(id: 17, phII: "15:40", phI: "16:00"),
        BusTime(id: 18, phII: "16:10", phI: "16:30"),
        BusTime(id: 19, phII: "16:40", phI: "17:00"),
        BusTime(id: 20, phII: "17:10", phI: "17:30"),
        BusTime(id: 21, phII: "17:40", phI: "18:00"),
        BusTime(id: 22, phII: "18:10", phI: "18:30"),
        BusTime(id: 23, phII: "18:40", phI: "19:00"),
        BusTime(id: 24, phII: "19:10", phI: "19:40"),
        BusTime(id: 25, phII: "19:50", phI: "20:00"),
        BusTime(id: 26, phII: "20:10", phI: "20:30"),
        BusTime(id: 27, phII: "20:40", phI: "21:00"),
        BusTime(id: 28, phII: "21:10", phI: "21:30"),
        BusTime(id: 29, phII: "21:40", phI: "22:00"),
        BusTime(id: 30, phII: "22:10", phI: "22:30"),
        BusTime(id: 31, phII: "22:40", phI: "23:00")
    ]

    private static let compiledWeekday = compile(weekday)
    private static let compiledSaturday = compile(saturday)
    private static let compiledSundayOrHoliday = compile(sundayOrHoliday)

    public static func getCurrentSchedule(_ dayType: DayType) -> [BusTime] {
        switch dayType {
        case .weekday:         return weekday
        case .saturday:        return saturday
        case .sundayOrHoliday: return sundayOrHoliday
        }
    }

    static func compiled(_ dayType: DayType) -> CompiledDaySchedule {
        switch dayType {
        case .weekday:         return compiledWeekday
        case .saturday:        return compiledSaturday
        case .sundayOrHoliday: return compiledSundayOrHoliday
        }
    }

    public static func nextDepartureState(
        for location: Location,
        dayType: DayType,
        currentSecondsFromMidnight: Int
    ) -> NextDepartureState {
        if location == .phIParkingLot,
           activeReturnImmediatelyWindow(for: dayType, currentSecondsFromMidnight: currentSecondsFromMidnight) != nil {
            return .returnImmediately
        }

        if let next = nextScheduledDeparture(
            for: location,
            dayType: dayType,
            currentSecondsFromMidnight: currentSecondsFromMidnight
        ) {
            return .scheduled(time: next.time, departureSecondsFromMidnight: next.departureSecondsFromMidnight)
        }

        return .noMoreBuses
    }

    public static func upcomingDepartures(
        for location: Location,
        dayType: DayType,
        currentSecondsFromMidnight: Int,
        limit: Int = 3
    ) -> [String] {
        guard limit > 0 else { return [] }
        let departures = compiled(dayType).departures(for: location)
        let firstUpcomingIndex = firstDepartureIndex(in: departures, after: currentSecondsFromMidnight) + 1
        guard firstUpcomingIndex < departures.count else { return [] }
        let count = min(limit, departures.count - firstUpcomingIndex)
        return departures[firstUpcomingIndex..<(firstUpcomingIndex + count)].map(\.time)
    }

    /// Binary search returning the smallest index in sorted `departures` whose
    /// `seconds` is strictly greater than `currentSecondsFromMidnight`, or
    /// `departures.count` if no later departure exists.
    static func firstDepartureIndex(
        in departures: [ScheduledDeparture],
        after currentSecondsFromMidnight: Int
    ) -> Int {
        var low = 0
        var high = departures.count
        while low < high {
            let mid = low + (high - low) / 2
            if departures[mid].seconds <= currentSecondsFromMidnight {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    static func activeReturnImmediatelyWindow(
        for dayType: DayType,
        currentSecondsFromMidnight: Int
    ) -> ReturnImmediatelyWindow? {
        compiled(dayType).returnImmediatelyWindows.first {
            currentSecondsFromMidnight >= $0.startSeconds && currentSecondsFromMidnight < $0.endSeconds
        }
    }

    public static func secondsFromTimeString(_ timeString: String) -> Int? {
        let utf8 = timeString.utf8
        guard utf8.count == 5 else { return nil }

        var index = utf8.startIndex
        let h1 = utf8[index]; utf8.formIndex(after: &index)
        let h2 = utf8[index]; utf8.formIndex(after: &index)
        let colon = utf8[index]; utf8.formIndex(after: &index)
        let m1 = utf8[index]; utf8.formIndex(after: &index)
        let m2 = utf8[index]

        let zero = UInt8(ascii: "0")
        let nine = UInt8(ascii: "9")
        guard colon == UInt8(ascii: ":"),
              h1 >= zero, h1 <= nine,
              h2 >= zero, h2 <= nine,
              m1 >= zero, m1 <= nine,
              m2 >= zero, m2 <= nine else {
            return nil
        }

        let hour = Int(h1 - zero) * 10 + Int(h2 - zero)
        let minute = Int(m1 - zero) * 10 + Int(m2 - zero)
        guard hour < 24, minute < 60 else { return nil }

        return (hour * 60 + minute) * 60
    }

    static func compile(_ schedule: [BusTime]) -> CompiledDaySchedule {
        var phIIDepartures: [ScheduledDeparture] = []
        var phIDepartures: [ScheduledDeparture] = []
        var windows: [ReturnImmediatelyWindow] = []
        var timetableRows: [CompiledTimetableRow] = []
        var phIIFirstServiceStart: ServiceStart?
        var phIFirstServiceStart: ServiceStart?

        phIIDepartures.reserveCapacity(schedule.count)
        phIDepartures.reserveCapacity(schedule.count)
        timetableRows.reserveCapacity(schedule.count)

        let parsedPhIISeconds = schedule.map { secondsFromTimeString($0.phII) }

        for index in schedule.indices {
            let busTime = schedule[index]
            let isLoop = busTime.phI == BusScheduleStrings.returnImmediatelyToken
            let phIISeconds = parsedPhIISeconds[index]
            let phIITime = phIISeconds != nil ? busTime.phII : nil

            if let phIISeconds {
                phIIDepartures.append(ScheduledDeparture(time: busTime.phII, seconds: phIISeconds))
                if phIIFirstServiceStart == nil {
                    phIIFirstServiceStart = .scheduled(time: busTime.phII)
                }
            }

            let phISeconds = isLoop ? nil : secondsFromTimeString(busTime.phI)
            let phITime = phISeconds != nil ? busTime.phI : nil

            if let phISeconds {
                phIDepartures.append(ScheduledDeparture(time: busTime.phI, seconds: phISeconds))
                if phIFirstServiceStart == nil {
                    phIFirstServiceStart = .scheduled(time: busTime.phI)
                }
            } else if isLoop, phIISeconds != nil, phIFirstServiceStart == nil {
                phIFirstServiceStart = .returnImmediately(startTime: busTime.phII)
            }

            let loopEndSeconds: Int? = (isLoop && index + 1 < schedule.count)
                ? parsedPhIISeconds[index + 1]
                : nil

            timetableRows.append(CompiledTimetableRow(
                id: busTime.id,
                phIITime: phIITime,
                phIISeconds: phIISeconds,
                phITime: phITime,
                phISeconds: phISeconds,
                isPhIReturnImmediately: isLoop,
                loopEndSeconds: loopEndSeconds
            ))
        }

        var index = schedule.startIndex
        while index < schedule.endIndex {
            guard timetableRows[index].isPhIReturnImmediately else {
                index += 1
                continue
            }

            let blockStartIndex = index
            while index < schedule.endIndex && timetableRows[index].isPhIReturnImmediately {
                index += 1
            }

            guard index < schedule.endIndex,
                  let startSeconds = parsedPhIISeconds[blockStartIndex],
                  let endSeconds = parsedPhIISeconds[index] else {
                continue
            }

            windows.append(ReturnImmediatelyWindow(
                startSeconds: startSeconds,
                endTime: schedule[index].phII,
                endSeconds: endSeconds
            ))
        }

        return CompiledDaySchedule(
            phIIDepartures: phIIDepartures,
            phIDepartures: phIDepartures,
            returnImmediatelyWindows: windows,
            timetableRows: timetableRows,
            phIIFirstServiceStart: phIIFirstServiceStart,
            phIFirstServiceStart: phIFirstServiceStart
        )
    }
}
