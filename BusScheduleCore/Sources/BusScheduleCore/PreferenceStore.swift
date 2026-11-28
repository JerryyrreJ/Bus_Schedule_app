import Foundation

/// Persistence and conflict resolution without App Group or WidgetKit side effects.
/// SharedStore supplies the entitled defaults and UI invalidation callbacks.
struct PreferenceStore {
    /// Point-in-time snapshot of the persisted override, avoiding repeated UserDefaults
    /// lookups when resolving effective day types across multi-entry widget timelines.
    struct OverrideSnapshot: Sendable {
        let override: DayType?
        let expiresAt: TimeInterval

        func override(for date: Date) -> DayType? {
            guard let override, expiresAt > 0, !(date.timeIntervalSince1970 >= expiresAt) else {
                return nil
            }
            return override
        }

        func effectiveDayType(
            for date: Date,
            calendar: Calendar = Schedule.campusCalendar
        ) -> (dayType: DayType, isManualOverride: Bool) {
            let auto = DayType.automatic(for: date, calendar: calendar)
            guard let activeOverride = override(for: date), activeOverride != auto else {
                return (auto, false)
            }
            return (activeOverride, true)
        }
    }

    /// Highest consecutive integer accurately incrementable in IEEE-754 Double (`2^53 - 1`,
    /// where `maxSafeLogicalRevision + 1` still advances strictly by +1).
    static let maxSafeLogicalRevision: TimeInterval = 9_007_199_254_740_991

    static func isValidLogicalRevision(_ revision: TimeInterval) -> Bool {
        revision.isFinite && revision >= 0 && revision <= maxSafeLogicalRevision
    }

    let defaults: UserDefaults
    var overrideDidChange: () -> Void = {}
    var routeDidChange: () -> Void = {}

    private static func sanitizedRevision(_ raw: TimeInterval) -> TimeInterval {
        guard raw.isFinite, raw >= 0, raw <= maxSafeLogicalRevision + 1 else { return 0 }
        return raw
    }

    var overrideValue: String { defaults.string(forKey: SharedStore.dayTypeOverrideKey) ?? "" }
    var overrideRevision: TimeInterval { Self.sanitizedRevision(defaults.double(forKey: SharedStore.dayTypeOverrideUpdatedAtKey)) }
    var overrideSource: String {
        SharedStore.normalizedSourceDeviceID(defaults.string(forKey: SharedStore.dayTypeOverrideSourceDeviceIDKey))
    }
    var overrideExpiresAt: TimeInterval {
        overrideExpiresAt(for: overrideValue)
    }

    private func overrideExpiresAt(for rawValue: String) -> TimeInterval {
        if defaults.object(forKey: SharedStore.dayTypeOverrideExpiresAtKey) != nil {
            let stored = defaults.double(forKey: SharedStore.dayTypeOverrideExpiresAtKey)
            return stored.isFinite && stored >= 0 ? stored : 0
        }
        // Migration for versions that used an epoch timestamp as the revision.
        let rev = overrideRevision
        guard !rawValue.isEmpty, rev > 0 else { return 0 }
        return SharedStore.nextStartOfDay(after: Date(timeIntervalSince1970: rev)).timeIntervalSince1970
    }

    func overrideSnapshot() -> OverrideSnapshot {
        let rawValue = overrideValue
        guard !rawValue.isEmpty, let parsed = DayType(rawValue: rawValue) else {
            return OverrideSnapshot(override: nil, expiresAt: 0)
        }
        return OverrideSnapshot(override: parsed, expiresAt: overrideExpiresAt(for: rawValue))
    }

    func readOverride(for date: Date) -> DayType? {
        overrideSnapshot().override(for: date)
    }

    func isOverrideExpired(for date: Date) -> Bool {
        isOverrideExpired(rawValue: overrideValue, for: date)
    }

    private func isOverrideExpired(rawValue: String, for date: Date) -> Bool {
        guard !rawValue.isEmpty else { return false }
        let expiry = overrideExpiresAt(for: rawValue)
        // Fail-closed: a non-empty override without a valid positive expiration cannot persist indefinitely.
        guard expiry > 0 else { return true }
        return date.timeIntervalSince1970 >= expiry
    }

    /// Drops expired, redundant (matching auto), or corrupted overrides locally
    /// without bumping the logical revision or publishing a competing sync update.
    @discardableResult
    func selfHealOverride(for date: Date, calendar: Calendar = Schedule.campusCalendar) -> Bool {
        let rawValue = overrideValue
        guard !rawValue.isEmpty else { return false }

        let storedOverride = DayType(rawValue: rawValue)
        let shouldClear = storedOverride == nil
            || isOverrideExpired(rawValue: rawValue, for: date)
            || storedOverride == DayType.automatic(for: date, calendar: calendar)
        guard shouldClear else {
            return false
        }

        defaults.set("", forKey: SharedStore.dayTypeOverrideKey)
        defaults.set(0.0, forKey: SharedStore.dayTypeOverrideExpiresAtKey)
        return true
    }

    @discardableResult
    func applyOverride(_ value: String, revision: TimeInterval, source: String, expiresAt: TimeInterval) -> Bool {
        let normalizedSource = SharedStore.normalizedSourceDeviceID(source)
        let oldValue = overrideValue
        let oldExpiry = overrideExpiresAt(for: oldValue)
        guard oldValue != value || overrideRevision != revision || overrideSource != normalizedSource || oldExpiry != expiresAt else {
            return false
        }
        defaults.set(value, forKey: SharedStore.dayTypeOverrideKey)
        defaults.set(revision, forKey: SharedStore.dayTypeOverrideUpdatedAtKey)
        defaults.set(normalizedSource, forKey: SharedStore.dayTypeOverrideSourceDeviceIDKey)
        defaults.set(expiresAt, forKey: SharedStore.dayTypeOverrideExpiresAtKey)
        // Expiry affects future timeline entries even when the raw day type is unchanged.
        guard oldValue != value || oldExpiry != expiresAt else { return false }
        overrideDidChange()
        return true
    }

    @discardableResult
    func applyIncomingOverride(_ value: String, revision: TimeInterval, source: String, expiresAt: TimeInterval) -> Bool {
        guard value.isEmpty || DayType(rawValue: value) != nil,
              Self.isValidLogicalRevision(revision),
              expiresAt.isFinite, (value.isEmpty ? expiresAt == 0 : expiresAt > 0) else { return false }
        let normalizedSource = SharedStore.normalizedSourceDeviceID(source)
        // Expiration affects visibility, not revision ordering. An old queued message
        // must not roll back the logical clock after the local override has expired.
        let comparison = SharedStore.compareIncoming(
            incomingRevision: revision, incomingSourceDeviceID: normalizedSource,
            localRevision: overrideRevision, localSourceDeviceID: overrideSource
        )
        guard comparison > 0 || (comparison == 0 && overrideValue == value && overrideExpiresAt == expiresAt) else {
            return false
        }
        return applyOverride(value, revision: revision, source: normalizedSource, expiresAt: expiresAt)
    }

    var primaryRoute: Location {
        Location(rawValue: defaults.string(forKey: SharedStore.primaryRouteKey) ?? "") ?? .phIINewCampus
    }
    var routeRevision: TimeInterval { Self.sanitizedRevision(defaults.double(forKey: SharedStore.primaryRouteUpdatedAtKey)) }
    var routeSource: String {
        SharedStore.normalizedSourceDeviceID(defaults.string(forKey: SharedStore.primaryRouteSourceDeviceIDKey))
    }

    @discardableResult
    func applyRoute(_ route: Location, revision: TimeInterval, source: String) -> Bool {
        let normalizedSource = SharedStore.normalizedSourceDeviceID(source)
        let oldRoute = primaryRoute
        defaults.set(route.rawValue, forKey: SharedStore.primaryRouteKey)
        defaults.set(revision, forKey: SharedStore.primaryRouteUpdatedAtKey)
        defaults.set(normalizedSource, forKey: SharedStore.primaryRouteSourceDeviceIDKey)
        guard oldRoute != route else { return false }
        routeDidChange()
        return true
    }

    @discardableResult
    func applyIncomingRoute(_ value: String, revision: TimeInterval, source: String) -> Bool {
        guard let route = Location(rawValue: value),
              Self.isValidLogicalRevision(revision) else { return false }
        let normalizedSource = SharedStore.normalizedSourceDeviceID(source)
        let comparison = SharedStore.compareIncoming(
            incomingRevision: revision, incomingSourceDeviceID: normalizedSource,
            localRevision: routeRevision, localSourceDeviceID: routeSource
        )
        guard comparison > 0 || (comparison == 0 &&
              defaults.string(forKey: SharedStore.primaryRouteKey) == nil) else { return false }
        return applyRoute(route, revision: revision, source: normalizedSource)
    }
}
