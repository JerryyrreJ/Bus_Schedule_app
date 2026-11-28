import Foundation
import Testing
@testable import BusScheduleCore

@Suite("Preference persistence and incoming sync")
struct PreferenceStoreTests {
    private func withStore(_ body: (UserDefaults) throws -> Void) throws {
        let name = "BusSchedulePreferenceTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @Test("Override is visible before expiry and absent at or after expiry")
    func expirationBoundary() throws {
        try withStore { defaults in
            let store = PreferenceStore(defaults: defaults)
            store.applyOverride("saturday", revision: 1, source: "phone", expiresAt: 1000)
            #expect(store.readOverride(for: Date(timeIntervalSince1970: 999)) == .saturday)
            #expect(store.readOverride(for: Date(timeIntervalSince1970: 1000)) == nil)
            #expect(store.readOverride(for: Date(timeIntervalSince1970: 1001)) == nil)
            #expect(store.overrideRevision == 1) // Expiration does not reset the logical clock.
        }
    }

    @Test("Expired local override still rejects older queued messages")
    func expiredOverrideRejectsStaleMessage() throws {
        try withStore { defaults in
            let store = PreferenceStore(defaults: defaults)
            store.applyOverride("saturday", revision: 10, source: "phone", expiresAt: 1)
            #expect(!store.applyIncomingOverride("weekday", revision: 9, source: "watch", expiresAt: 3000))
            #expect(store.overrideValue == "saturday")
            #expect(store.overrideRevision == 10)
            #expect(store.applyIncomingOverride("weekday", revision: 11, source: "watch", expiresAt: 3000))
            #expect(store.overrideValue == "weekday")
            #expect(store.overrideRevision == 11)
        }
    }

    @Test("Renewing the same override invalidates widgets when its expiration changes")
    func renewalInvalidatesTimeline() throws {
        try withStore { defaults in
            var notifications = 0
            let store = PreferenceStore(defaults: defaults, overrideDidChange: { notifications += 1 })
            store.applyOverride("saturday", revision: 1, source: "phone", expiresAt: 1000)
            #expect(notifications == 1)
            #expect(store.applyIncomingOverride("saturday", revision: 2, source: "watch", expiresAt: 2000))
            #expect(notifications == 2)
            #expect(store.readOverride(for: Date(timeIntervalSince1970: 1500)) == .saturday)
            #expect(!store.applyIncomingOverride("saturday", revision: 3, source: "watch", expiresAt: 2000))
            #expect(store.overrideRevision == 3)
            #expect(notifications == 2) // Revision-only changes do not invalidate UI.
        }
    }

    @Test("Duplicate messages are idempotent and equal revisions use the source tie breaker")
    func duplicateAndTieResolution() throws {
        try withStore { defaults in
            var notifications = 0
            let store = PreferenceStore(defaults: defaults, overrideDidChange: { notifications += 1 })
            store.applyOverride("saturday", revision: 2, source: "phone", expiresAt: 1000)
            #expect(!store.applyIncomingOverride("saturday", revision: 2, source: "phone", expiresAt: 1000))
            #expect(!store.applyIncomingOverride("weekday", revision: 2, source: "a", expiresAt: 1000))
            #expect(store.applyIncomingOverride("weekday", revision: 2, source: "watch", expiresAt: 1000))
            #expect(store.overrideValue == "weekday")
            #expect(store.overrideSource == "watch")
            #expect(notifications == 2)
            #expect(store.applyIncomingOverride("", revision: 3, source: "phone", expiresAt: 0))
            #expect(store.readOverride(for: Date(timeIntervalSince1970: 500)) == nil)
        }
    }

    @Test("Malformed sync payload fields cannot corrupt stored preferences")
    func invalidPayloadsAreRejected() throws {
        try withStore { defaults in
            let store = PreferenceStore(defaults: defaults)
            #expect(!store.applyIncomingOverride("invalid", revision: 100, source: "watch", expiresAt: 1000))
            #expect(!store.applyIncomingOverride("saturday", revision: .nan, source: "watch", expiresAt: 1000))
            #expect(!store.applyIncomingOverride("saturday", revision: 1, source: "watch", expiresAt: .infinity))
            #expect(!store.applyIncomingRoute("invalid", revision: 100, source: "watch"))
            #expect(!store.applyIncomingRoute("phIParkingLot", revision: .infinity, source: "watch"))
            #expect(store.overrideValue.isEmpty)
            #expect(store.primaryRoute == .phIINewCampus)
        }
    }

    @Test("Route persistence rejects old messages and notifies only on a route change")
    func routeApplicationAndPersistence() throws {
        try withStore { defaults in
            var notifications = 0
            let store = PreferenceStore(defaults: defaults, routeDidChange: { notifications += 1 })
            #expect(store.applyIncomingRoute("phIParkingLot", revision: 2, source: "watch"))
            #expect(!store.applyIncomingRoute("phIINewCampus", revision: 1, source: "phone"))
            #expect(!store.applyIncomingRoute("phIParkingLot", revision: 3, source: "phone"))
            #expect(store.routeRevision == 3)
            #expect(notifications == 1)
            #expect(PreferenceStore(defaults: defaults).primaryRoute == .phIParkingLot)
        }
    }

    @Test("Incoming overrides must specify positive expiry, and non-expiring corrupted overrides fail closed")
    func nonExpiringAndCorruptedOverridesFailClosed() throws {
        try withStore { defaults in
            let store = PreferenceStore(defaults: defaults)
            // Non-empty override with zero or negative expiry is rejected.
            #expect(!store.applyIncomingOverride("saturday", revision: 1, source: "watch", expiresAt: 0))
            #expect(!store.applyIncomingOverride("saturday", revision: 1, source: "watch", expiresAt: -10))
            // Empty clearing override with positive expiry is rejected.
            #expect(!store.applyIncomingOverride("", revision: 1, source: "watch", expiresAt: 1000))
            #expect(store.overrideValue.isEmpty)

            // Simulate corrupted/tampered UserDefaults holding a non-empty override with expiresAt == 0 or NaN.
            defaults.set("saturday", forKey: SharedStore.dayTypeOverrideKey)
            defaults.set(5.0, forKey: SharedStore.dayTypeOverrideUpdatedAtKey)
            defaults.set(0.0, forKey: SharedStore.dayTypeOverrideExpiresAtKey)
            #expect(store.isOverrideExpired(for: Date(timeIntervalSince1970: 500)))
            #expect(store.readOverride(for: Date(timeIntervalSince1970: 500)) == nil)

            defaults.set(Double.nan, forKey: SharedStore.dayTypeOverrideExpiresAtKey)
            #expect(store.isOverrideExpired(for: Date(timeIntervalSince1970: 500)))
            #expect(store.readOverride(for: Date(timeIntervalSince1970: 500)) == nil)
        }
    }

    @Test("Logical revisions reject precision-loss bounds and recover from NaN or infinity")
    func revisionPrecisionAndRecoveryBounds() throws {
        try withStore { defaults in
            let store = PreferenceStore(defaults: defaults)
            let unsafeRevision = PreferenceStore.maxSafeLogicalRevision + 1
            #expect(!store.applyIncomingOverride("saturday", revision: unsafeRevision, source: "watch", expiresAt: 1000))
            #expect(!store.applyIncomingOverride("saturday", revision: .greatestFiniteMagnitude, source: "watch", expiresAt: 1000))
            #expect(!store.applyIncomingRoute("phIParkingLot", revision: unsafeRevision, source: "watch"))

            // Boundary at maxSafeLogicalRevision is accepted and local clock can still strictly increment by +1.
            #expect(store.applyIncomingOverride("saturday", revision: PreferenceStore.maxSafeLogicalRevision, source: "watch", expiresAt: 1000))
            let incremented = SharedStore.nextLogicalRevision(after: store.overrideRevision)
            #expect(incremented == PreferenceStore.maxSafeLogicalRevision + 1)
            #expect(incremented > store.overrideRevision)

            // Corrupted NaN/infinite/negative local clocks self-heal to 1 instead of staying NaN/infinity.
            #expect(SharedStore.nextLogicalRevision(after: .nan) == 1)
            #expect(SharedStore.nextLogicalRevision(after: .infinity) == 1)
            #expect(SharedStore.nextLogicalRevision(after: -5) == 1)
        }
    }

    @Test("Source device ID normalization strips control characters and caps length")
    func sourceDeviceIDSanitization() {
        #expect(SharedStore.normalizedSourceDeviceID(nil) == "unknown-device")
        #expect(SharedStore.normalizedSourceDeviceID("  \n\r\t  ") == "unknown-device")
        #expect(SharedStore.normalizedSourceDeviceID("dev\n1\r\0id") == "dev1id")
        let overlong = String(repeating: "a", count: 200)
        #expect(SharedStore.normalizedSourceDeviceID(overlong).count == 128)
    }

    @Test("Watch sync payload parsing handles NSNumber, TimeInterval, missing keys, and applies safely")
    func watchSyncPayloadParsingAndApplication() throws {
        try withStore { defaults in
            let store = PreferenceStore(defaults: defaults)
            let rawPayload: [String: Any] = [
                SharedStore.dayTypeOverrideKey: "saturday",
                SharedStore.dayTypeOverrideUpdatedAtKey: NSNumber(value: 7),
                SharedStore.dayTypeOverrideExpiresAtKey: TimeInterval(2000),
                SharedStore.dayTypeOverrideSourceDeviceIDKey: "  watch\n-1  ",
                SharedStore.primaryRouteKey: "phIParkingLot",
                SharedStore.primaryRouteUpdatedAtKey: NSNumber(value: 4),
                SharedStore.primaryRouteSourceDeviceIDKey: "\r\n",
            ]

            let parsed = WatchPreferenceSync.parsePayload(rawPayload)
            #expect(parsed.overrideValue == "saturday")
            #expect(parsed.overrideUpdatedAt == 7)
            #expect(parsed.overrideExpiresAt == 2000)
            #expect(parsed.overrideSourceDeviceID == "watch-1")
            #expect(parsed.routeValue == "phIParkingLot")
            #expect(parsed.routeUpdatedAt == 4)
            #expect(parsed.routeSourceDeviceID == "unknown-device")

            let applied = WatchPreferenceSync.applyParsedPayload(parsed, to: store)
            #expect(applied.overrideApplied)
            #expect(applied.routeApplied)
            #expect(store.readOverride(for: Date(timeIntervalSince1970: 1500)) == .saturday)
            #expect(store.primaryRoute == .phIParkingLot)

            let emptyParsed = WatchPreferenceSync.parsePayload([:])
            #expect(emptyParsed.overrideValue == nil)
            #expect(emptyParsed.overrideUpdatedAt == 0)
            #expect(emptyParsed.routeValue == nil)
            #expect(emptyParsed.routeUpdatedAt == 0)
        }
    }

    @Test("Self-healing expired, redundant, or corrupted overrides preserves sync revision and prevents midnight race")
    func selfHealOverridePreservesRevisionAndPreventsRace() throws {
        try withStore { watchDefaults in
            try withStore { phoneDefaults in
                var notifications = 0
                let watchStore = PreferenceStore(defaults: watchDefaults, overrideDidChange: { notifications += 1 })
                let phoneStore = PreferenceStore(defaults: phoneDefaults)

                let fridayNight = try #require(Schedule.campusCalendar.date(
                    from: DateComponents(year: 2026, month: 5, day: 8, hour: 23, minute: 30)
                ))
                let saturdayMidnight = SharedStore.nextStartOfDay(after: fridayNight)

                // Both devices start synced at rev 5 with an override expiring at Saturday 00:00.
                watchStore.applyOverride("sundayOrHoliday", revision: 5, source: "phone", expiresAt: saturdayMidnight.timeIntervalSince1970)
                phoneStore.applyOverride("sundayOrHoliday", revision: 5, source: "phone", expiresAt: saturdayMidnight.timeIntervalSince1970)
                notifications = 0

                // After midnight, Watch self-heals expired override locally without bumping revision or notifying.
                #expect(watchStore.selfHealOverride(for: saturdayMidnight))
                #expect(watchStore.overrideValue.isEmpty)
                #expect(watchStore.overrideExpiresAt == 0)
                #expect(watchStore.overrideRevision == 5)
                #expect(watchStore.overrideSource == "phone")
                #expect(notifications == 0)
                #expect(!watchStore.selfHealOverride(for: saturdayMidnight))

                // Replaying the stale expired rev 5 message cannot resurrect the cleared override.
                #expect(!watchStore.applyIncomingOverride(
                    "sundayOrHoliday",
                    revision: 5,
                    source: "phone",
                    expiresAt: saturdayMidnight.timeIntervalSince1970
                ))
                #expect(watchStore.overrideValue.isEmpty)

                // Concurrently on Saturday, iPhone sets a fresh override at rev 6; Watch's rev 5 cannot clobber it.
                let sundayMidnight = SharedStore.nextStartOfDay(after: saturdayMidnight)
                phoneStore.applyOverride("weekday", revision: 6, source: "phone", expiresAt: sundayMidnight.timeIntervalSince1970)
                #expect(!phoneStore.applyIncomingOverride("", revision: 5, source: "phone", expiresAt: 0))
                #expect(phoneStore.readOverride(for: saturdayMidnight) == .weekday)
                #expect(watchStore.applyIncomingOverride("weekday", revision: 6, source: "phone", expiresAt: sundayMidnight.timeIntervalSince1970))
                #expect(watchStore.readOverride(for: saturdayMidnight) == .weekday)

                // Redundant override (matches Saturday auto) is also healed cleanly.
                let mondayNoon = try #require(Schedule.campusCalendar.date(
                    from: DateComponents(year: 2026, month: 5, day: 11, hour: 12)
                ))
                let tuesdayMidnight = SharedStore.nextStartOfDay(after: mondayNoon)
                watchStore.applyOverride("weekday", revision: 7, source: "watch", expiresAt: tuesdayMidnight.timeIntervalSince1970)
                #expect(watchStore.selfHealOverride(for: mondayNoon))
                #expect(watchStore.overrideValue.isEmpty)
                #expect(watchStore.overrideRevision == 7)
            }
        }
    }

    @Test("OverrideSnapshot resolves expiration and auto-redundancy identically to live reads")
    func overrideSnapshotBoundaries() throws {
        try withStore { defaults in
            let store = PreferenceStore(defaults: defaults)
            let fridayNoon = try #require(Schedule.campusCalendar.date(
                from: DateComponents(year: 2026, month: 5, day: 8, hour: 12)
            ))
            let saturdayMidnight = SharedStore.nextStartOfDay(after: fridayNoon)

            // Empty store snapshot falls back to auto
            let emptySnap = store.overrideSnapshot()
            let emptyResolved = emptySnap.effectiveDayType(for: fridayNoon)
            #expect(emptyResolved.dayType == .weekday)
            #expect(!emptyResolved.isManualOverride)

            // Active Saturday override on Friday expires at Saturday 00:00
            store.applyOverride("saturday", revision: 1, source: "phone", expiresAt: saturdayMidnight.timeIntervalSince1970)
            let activeSnap = store.overrideSnapshot()
            let beforeMidnight = activeSnap.effectiveDayType(for: saturdayMidnight.addingTimeInterval(-1))
            #expect(beforeMidnight.dayType == .saturday)
            #expect(beforeMidnight.isManualOverride)

            let atMidnight = activeSnap.effectiveDayType(for: saturdayMidnight)
            #expect(atMidnight.dayType == .saturday)
            #expect(!atMidnight.isManualOverride)

            // Redundant weekday override on Friday is treated as automatic (not manual)
            store.applyOverride("weekday", revision: 2, source: "phone", expiresAt: saturdayMidnight.timeIntervalSince1970)
            let redundantSnap = store.overrideSnapshot()
            let redundantResolved = redundantSnap.effectiveDayType(for: fridayNoon)
            #expect(redundantResolved.dayType == .weekday)
            #expect(!redundantResolved.isManualOverride)
        }
    }

    @Test("Watch sync payload round-trips cleanly from source PreferenceStore to peer store")
    func watchSyncPayloadEncodeDecodeRoundTrip() throws {
        try withStore { phoneDefaults in
            try withStore { watchDefaults in
                let phoneStore = PreferenceStore(defaults: phoneDefaults)
                let watchStore = PreferenceStore(defaults: watchDefaults)

                phoneStore.applyOverride("sundayOrHoliday", revision: 4, source: "phone-1", expiresAt: 5000)
                phoneStore.applyRoute(.phIParkingLot, revision: 3, source: "phone-1")

                let snapshot = WatchPreferenceSync.snapshotPayload(from: phoneStore)
                let encoded = WatchPreferenceSync.encodePayload(snapshot)
                let parsed = WatchPreferenceSync.parsePayload(encoded)
                #expect(parsed == snapshot)

                let applied = WatchPreferenceSync.applyParsedPayload(parsed, to: watchStore)
                #expect(applied.overrideApplied)
                #expect(applied.routeApplied)
                #expect(watchStore.readOverride(for: Date(timeIntervalSince1970: 4999)) == .sundayOrHoliday)
                #expect(watchStore.primaryRoute == .phIParkingLot)
                #expect(watchStore.overrideRevision == 4)
                #expect(watchStore.routeRevision == 3)
            }
        }
    }
}
