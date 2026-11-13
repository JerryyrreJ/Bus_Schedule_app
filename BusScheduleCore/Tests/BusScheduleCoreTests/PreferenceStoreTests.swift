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
}
