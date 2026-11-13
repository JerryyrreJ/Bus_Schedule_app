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

    private static var preferenceStore: PreferenceStore {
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
        let value = dayType?.rawValue ?? ""
        let updatedAt = nextLogicalRevision(after: localOverrideUpdatedAt())
        let expiresAt = dayType.map { _ in nextStartOfDay(after: sourceDate).timeIntervalSince1970 } ?? 0
        applyOverrideValue(
            value,
            updatedAt: updatedAt,
            sourceDeviceID: localDeviceID(),
            expiresAt: expiresAt
        )
        WatchPreferenceSync.shared.publishLocalPreferences(transferComplication: true)
    }

    /// Returns the user's preferred route from the local App Group store.
    /// Defaults to Phase II -> Phase I when unset.
    public static func readPrimaryRoute() -> Location {
        let localValue = localDefaults.string(forKey: primaryRouteKey) ?? ""
        return Location(rawValue: localValue) ?? .phIINewCampus
    }

    /// Persist the latest chosen route and republish it to the paired device.
    public static func writePrimaryRoute(_ route: Location) {
        let updatedAt = nextLogicalRevision(after: localPrimaryRouteUpdatedAt())
        applyPrimaryRoute(route, updatedAt: updatedAt, sourceDeviceID: localDeviceID())
        WatchPreferenceSync.shared.publishLocalPreferences(transferComplication: true)
    }

    /// Self-heal the override: if it expired at local midnight, became
    /// redundant, or contains an invalid raw value, drop it. Call from main
    /// apps on launch / foreground / midnight rollover. Don't call from a
    /// TimelineProvider — that's snapshot work, side-effect free.
    public static func selfHealOverride(for date: Date = Date()) {
        let rawValue = localOverrideValue()
        guard !rawValue.isEmpty else { return }

        let auto = DayType.automatic(for: date)
        let storedOverride = DayType(rawValue: rawValue)
        if storedOverride == nil || isOverrideExpired(for: date) || storedOverride == auto {
            writeOverride(nil)
        }
    }

    /// Start cross-device sync via WatchConnectivity. Idempotent — safe to
    /// call from each foreground app's init.
    public static func startWatchSync() {
        WatchPreferenceSync.shared.start()
    }

    static func localOverrideValue() -> String {
        localDefaults.string(forKey: dayTypeOverrideKey) ?? ""
    }

    static func localOverrideUpdatedAt() -> TimeInterval {
        preferenceStore.overrideRevision
    }

    static func localOverrideExpiresAt() -> TimeInterval {
        preferenceStore.overrideExpiresAt
    }

    static func localOverrideSourceDeviceID() -> String {
        normalizedSourceDeviceID(
            localDefaults.string(forKey: dayTypeOverrideSourceDeviceIDKey)
        )
    }

    static func localPrimaryRouteValue() -> String {
        localDefaults.string(forKey: primaryRouteKey) ?? Location.phIINewCampus.rawValue
    }

    static func localPrimaryRouteUpdatedAt() -> TimeInterval {
        preferenceStore.routeRevision
    }

    static func localPrimaryRouteSourceDeviceID() -> String {
        normalizedSourceDeviceID(
            localDefaults.string(forKey: primaryRouteSourceDeviceIDKey)
        )
    }

    static func hasStoredPrimaryRoute() -> Bool {
        localDefaults.string(forKey: primaryRouteKey) != nil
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

    static func writeLocalOverrideValue(_ value: String) {
        localDefaults.set(value, forKey: dayTypeOverrideKey)
    }

    static func writeLocalOverrideValue(
        _ value: String,
        updatedAt: TimeInterval,
        sourceDeviceID: String,
        expiresAt: TimeInterval
    ) {
        localDefaults.set(value, forKey: dayTypeOverrideKey)
        localDefaults.set(updatedAt, forKey: dayTypeOverrideUpdatedAtKey)
        localDefaults.set(sourceDeviceID, forKey: dayTypeOverrideSourceDeviceIDKey)
        localDefaults.set(expiresAt, forKey: dayTypeOverrideExpiresAtKey)
    }

    static func writeLocalPrimaryRoute(_ route: Location, updatedAt: TimeInterval, sourceDeviceID: String) {
        localDefaults.set(route.rawValue, forKey: primaryRouteKey)
        localDefaults.set(updatedAt, forKey: primaryRouteUpdatedAtKey)
        localDefaults.set(sourceDeviceID, forKey: primaryRouteSourceDeviceIDKey)
    }

    @discardableResult
    static func applyOverrideValue(
        _ value: String,
        updatedAt: TimeInterval,
        sourceDeviceID: String,
        expiresAt: TimeInterval
    ) -> Bool {
        preferenceStore.applyOverride(value, revision: updatedAt, source: sourceDeviceID, expiresAt: expiresAt)
    }

    @discardableResult
    static func applyIncomingOverrideValue(
        _ value: String,
        updatedAt: TimeInterval,
        sourceDeviceID: String,
        expiresAt: TimeInterval
    ) -> Bool {
        preferenceStore.applyIncomingOverride(value, revision: updatedAt, source: sourceDeviceID, expiresAt: expiresAt)
    }

    @discardableResult
    static func applyPrimaryRoute(
        _ route: Location,
        updatedAt: TimeInterval,
        sourceDeviceID: String
    ) -> Bool {
        preferenceStore.applyRoute(route, revision: updatedAt, source: sourceDeviceID)
    }

    @discardableResult
    static func applyIncomingPrimaryRouteValue(
        _ value: String,
        updatedAt: TimeInterval,
        sourceDeviceID: String
    ) -> Bool {
        preferenceStore.applyIncomingRoute(value, revision: updatedAt, source: sourceDeviceID)
    }

    static func nextStartOfDay(after date: Date, calendar: Calendar = .current) -> Date {
        let startOfDay = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? startOfDay.addingTimeInterval(24 * 60 * 60)
    }

    static func isOverrideExpired(for date: Date) -> Bool {
        preferenceStore.isOverrideExpired(for: date)
    }

    static func nextLogicalRevision(after current: TimeInterval) -> TimeInterval {
        guard current.isFinite, current >= 0, current <= PreferenceStore.maxSafeLogicalRevision else {
            return 1
        }
        return max(current + 1, 1)
    }

    static func normalizedSourceDeviceID(_ sourceDeviceID: String?) -> String {
        guard let sourceDeviceID else { return "unknown-device" }
        let strippedScalars = sourceDeviceID.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0)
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
    static func automatic(for date: Date, calendar: Calendar = .current) -> DayType {
        let weekday = calendar.component(.weekday, from: date)
        switch weekday {
        case 7:  return .saturday
        case 1:  return .sundayOrHoliday
        default: return .weekday
        }
    }

    /// Resolve the effective day type after applying any manual override.
    /// No side effects — safe inside a TimelineProvider.
    static func effective(for date: Date = Date()) -> (dayType: DayType, isManualOverride: Bool) {
        let auto = DayType.automatic(for: date)
        guard let override = SharedStore.readOverride(for: date) else {
            return (auto, false)
        }
        if override == auto {
            return (auto, false)
        }
        return (override, true)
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

