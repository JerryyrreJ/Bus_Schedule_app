//
//  SharedStore.swift
//  BusScheduleCore
//
//  App Group-backed persistence for the manual day-type override and
//  preferred route. Each device reads/writes its own local App Group store;
//  cross-device WatchConnectivity transport lives in WatchPreferenceSync.
//
//  NOTE: Personal-Apple-ID sideload builds can customize `appGroup` below
//  (and in the .entitlements files) to match a personal developer team.
//

import Foundation
import OSLog
import WidgetKit

public enum SharedStore {
    public static let appGroup = "group.Jerry-Lu.Bus-Schedule"
    public static let dayTypeOverrideKey = "dayTypeOverride"
    public static let dayTypeOverrideUpdatedAtKey = "dayTypeOverrideUpdatedAt"
    public static let dayTypeOverrideExpiresAtKey = "dayTypeOverrideExpiresAt"
    public static let dayTypeOverrideSourceDeviceIDKey = "dayTypeOverrideSourceDeviceID"
    public static let primaryRouteKey = "primaryRoute"
    public static let primaryRouteUpdatedAtKey = "primaryRouteUpdatedAt"
    public static let primaryRouteSourceDeviceIDKey = "primaryRouteSourceDeviceID"
    public static let syncDeviceIDKey = "syncDeviceID"

    private final class DefaultsCache: @unchecked Sendable {
        static let shared = DefaultsCache()
        let defaults: UserDefaults

        private init() {
            let group = SharedStore.appGroup
            if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil,
               let suite = UserDefaults(suiteName: group) {
                self.defaults = suite
            } else {
                Logger(subsystem: "Jerry-Lu.Bus-Schedule", category: "SharedStore").error(
                    "App Group container unavailable for \(group, privacy: .public); falling back to process-local UserDefaults.standard"
                )
                self.defaults = .standard
            }
        }
    }

    public static var localDefaults: UserDefaults {
        DefaultsCache.shared.defaults
    }

    static var preferenceStore: PreferenceStore {
        PreferenceStore(
            defaults: localDefaults,
            overrideDidChange: {
                WidgetCenter.shared.reloadAllTimelines()
                NotificationCenter.default.post(name: .dayTypeOverrideDidChange, object: nil)
            },
            routeDidChange: {
                WidgetCenter.shared.reloadAllTimelines()
                NotificationCenter.default.post(name: .primaryRouteDidChange, object: nil)
            }
        )
    }

    private static let disallowedDeviceIDScalars = CharacterSet.controlCharacters.union(.newlines)

    /// Returns the persisted manual override from the local App Group store
    /// (nil = follow auto). Manual overrides expire at the next local midnight.
    /// Cross-device convergence is handled by WatchConnectivity writing the
    /// latest received state into this store.
    public static func readOverride(for date: Date = Date()) -> DayType? {
        preferenceStore.readOverride(for: date)
    }

    /// Persist a manual override. Pass nil to clear. Writes locally and then
    /// republishes the latest state to the paired Watch when possible.
    public static func writeOverride(_ dayType: DayType?, sourceDate: Date = Date()) {
        let store = preferenceStore
        let value = dayType?.rawValue ?? ""
        let updatedAt = nextLogicalRevision(after: store.overrideRevision)
        let expiresAt = dayType.map { _ in nextStartOfDay(after: sourceDate).timeIntervalSince1970 } ?? 0
        store.applyOverride(
            value,
            revision: updatedAt,
            source: localDeviceID(),
            expiresAt: expiresAt
        )
        WatchPreferenceSync.shared.publishLocalPreferences(transferComplication: true)
    }

    /// Returns the user's preferred route from the local App Group store.
    /// Defaults to Phase II -> Phase I when unset.
    public static func readPrimaryRoute() -> Location {
        preferenceStore.primaryRoute
    }

    /// Persist the latest chosen route and republish it to the paired device.
    public static func writePrimaryRoute(_ route: Location) {
        let store = preferenceStore
        let updatedAt = nextLogicalRevision(after: store.routeRevision)
        store.applyRoute(route, revision: updatedAt, source: localDeviceID())
        WatchPreferenceSync.shared.publishLocalPreferences(transferComplication: true)
    }

    /// Self-heal the override: if it expired at campus midnight, became
    /// redundant, or contains an invalid raw value, drop it locally without
    /// advancing the sync revision. Call from main apps on launch / foreground /
    /// midnight rollover. Don't call from a TimelineProvider — that's snapshot
    /// work, side-effect free.
    public static func selfHealOverride(for date: Date = Date(), calendar: Calendar = Schedule.campusCalendar) {
        _ = preferenceStore.selfHealOverride(for: date, calendar: calendar)
    }

    /// Start cross-device sync via WatchConnectivity. Idempotent — safe to
    /// call from each foreground app's init.
    public static func startWatchSync() {
        WatchPreferenceSync.shared.start()
    }

    static func localDeviceID() -> String {
        if let existing = localDefaults.string(forKey: syncDeviceIDKey) {
            let normalized = normalizedSourceDeviceID(existing)
            if normalized != "unknown-device" {
                if normalized != existing {
                    localDefaults.set(normalized, forKey: syncDeviceIDKey)
                }
                return normalized
            }
        }

        let generated = UUID().uuidString
        localDefaults.set(generated, forKey: syncDeviceIDKey)
        return generated
    }

    public static func nextStartOfDay(after date: Date, calendar: Calendar = Schedule.campusCalendar) -> Date {
        let startOfDay = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay.addingTimeInterval(24 * 60 * 60)
    }

    static func nextLogicalRevision(after current: TimeInterval) -> TimeInterval {
        guard PreferenceStore.isValidLogicalRevision(current) else {
            return 1
        }
        return max(current + 1, 1)
    }

    static func normalizedSourceDeviceID(_ sourceDeviceID: String?) -> String {
        guard let sourceDeviceID else { return "unknown-device" }
        let strippedScalars = sourceDeviceID.unicodeScalars.filter {
            !disallowedDeviceIDScalars.contains($0)
        }
        let cleaned = String(String.UnicodeScalarView(strippedScalars))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "unknown-device" }
        return String(cleaned.prefix(128))
    }

    static func compareIncoming(
        incomingRevision: TimeInterval,
        incomingSourceDeviceID: String,
        localRevision: TimeInterval,
        localSourceDeviceID: String
    ) -> Int {
        if incomingRevision != localRevision {
            return incomingRevision > localRevision ? 1 : -1
        }

        let normalizedIncoming = normalizedSourceDeviceID(incomingSourceDeviceID)
        let normalizedLocal = normalizedSourceDeviceID(localSourceDeviceID)
        if normalizedIncoming == normalizedLocal { return 0 }
        return normalizedIncoming > normalizedLocal ? 1 : -1
    }
}

public extension Notification.Name {
    static let dayTypeOverrideDidChange = Notification.Name("BusSchedule.dayTypeOverrideDidChange")
    static let primaryRouteDidChange = Notification.Name("BusSchedule.primaryRouteDidChange")
}

// MARK: - DayType helpers

public extension DayType {
    /// Auto-detect day type from calendar weekday. Holiday detection is
    /// intentionally absent — the manual override exists to compensate.
    static func automatic(for date: Date, calendar: Calendar = Schedule.campusCalendar) -> DayType {
        let weekday = calendar.component(.weekday, from: date)
        switch weekday {
        case 7:  return .saturday
        case 1:  return .sundayOrHoliday
        default: return .weekday
        }
    }

    /// Resolve the effective day type after applying any manual override.
    /// No side effects — safe inside a TimelineProvider.
    static func effective(
        for date: Date = Date(),
        calendar: Calendar = Schedule.campusCalendar
    ) -> (dayType: DayType, isManualOverride: Bool) {
        SharedStore.preferenceStore.overrideSnapshot().effectiveDayType(for: date, calendar: calendar)
    }

    /// Cycle for the override chip's tap action. Skips the auto-matching value
    /// so a tap never produces a no-op.
    static func nextOverrideInCycle(from current: DayType?, currentAuto: DayType) -> DayType? {
        let manualOptions = DayType.allCases.filter { $0 != currentAuto }
        guard manualOptions.count == 2 else { return nil }

        switch current {
        case nil:                    return manualOptions[0]
        case manualOptions[0]:       return manualOptions[1]
        case manualOptions[1]:       return nil
        default:                     return nil
        }
    }
}

