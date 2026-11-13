//
//  WatchPreferenceSync.swift
//  BusScheduleCore
//
//  WatchConnectivity transport between iPhone and Apple Watch. SharedStore owns
//  local App Group persistence and conflict resolution; this file handles session
//  lifecycle, payload serialization, and structured privacy-aware logging.
//

import Foundation
import OSLog
#if canImport(WatchConnectivity)
import WatchConnectivity
#endif

struct WatchSyncPayload: Equatable, Sendable {
    let overrideValue: String?
    let overrideUpdatedAt: TimeInterval
    let overrideExpiresAt: TimeInterval
    let overrideSourceDeviceID: String
    let routeValue: String?
    let routeUpdatedAt: TimeInterval
    let routeSourceDeviceID: String
}

#if canImport(WatchConnectivity)
final class WatchPreferenceSync: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = WatchPreferenceSync()

    private static let logger = Logger(subsystem: "Jerry-Lu.Bus-Schedule", category: "WCSync")
    private let session = WCSession.default
    private let lock = NSLock()
    private var didStart = false
    private var hasPendingComplicationTransfer = false
    #if os(iOS)
    private var didLogWatchAppUnavailable = false
    #endif

    private override init() {
        super.init()
    }

    private var isAppExtension: Bool {
        Bundle.main.bundleURL.pathExtension == "appex"
    }

    func start() {
        guard !isAppExtension, WCSession.isSupported() else { return }
        lock.lock()
        let alreadyStarted = didStart
        if !alreadyStarted {
            didStart = true
        }
        lock.unlock()

        guard !alreadyStarted else {
            // Already wired up earlier in this process. If session is now
            // activated, push the latest local state so any value written
            // before activation completed still gets out.
            if session.activationState == .activated {
                publishLocalPreferences(transferComplication: consumePendingComplicationTransfer())
            }
            return
        }

        // Activation is async — do not call updateApplicationContext or read
        // receivedApplicationContext until activationDidCompleteWith fires.
        // Initial publish + apply-received both happen there.
        session.delegate = self
        session.activate()
        Self.logger.debug("start() called, session.activate() pending")
    }

    func publishLocalPreferences(transferComplication: Bool = false) {
        guard !isAppExtension, WCSession.isSupported() else { return }
        if transferComplication {
            markPendingComplicationTransfer()
        }
        ensureStartedForSend()
        guard session.activationState == .activated else { return }

        #if os(iOS)
        guard session.isPaired, session.isWatchAppInstalled else {
            logWatchAppUnavailableOnce()
            return
        }
        resetWatchAppUnavailableLog()
        #endif

        let shouldTransferComplication = consumePendingComplicationTransfer() || transferComplication

        // Snapshot local fields once so the log line and outgoing context match.
        let overrideValue = SharedStore.localOverrideValue()
        let overrideUpdatedAt = SharedStore.localOverrideUpdatedAt()
        let overrideExpiresAt = SharedStore.localOverrideExpiresAt()
        let overrideSourceDeviceID = SharedStore.localOverrideSourceDeviceID()
        let routeValue = SharedStore.localPrimaryRouteValue()
        let routeUpdatedAt = SharedStore.localPrimaryRouteUpdatedAt()
        let routeSourceDeviceID = SharedStore.localPrimaryRouteSourceDeviceID()

        let payload: [String: Any] = [
            SharedStore.dayTypeOverrideKey: overrideValue,
            SharedStore.dayTypeOverrideUpdatedAtKey: overrideUpdatedAt,
            SharedStore.dayTypeOverrideExpiresAtKey: overrideExpiresAt,
            SharedStore.dayTypeOverrideSourceDeviceIDKey: overrideSourceDeviceID,
            SharedStore.primaryRouteKey: routeValue,
            SharedStore.primaryRouteUpdatedAtKey: routeUpdatedAt,
            SharedStore.primaryRouteSourceDeviceIDKey: routeSourceDeviceID
        ]

        #if os(iOS)
        let pairingSummary = "paired=\(session.isPaired) installed=\(session.isWatchAppInstalled)"
        #else
        let pairingSummary = "iosCounterpart=\(session.isCompanionAppInstalled)"
        #endif

        Self.logger.debug(
            "publish state=\(self.session.activationState.rawValue, privacy: .public) \(pairingSummary, privacy: .public) route=\(routeValue, privacy: .public)@\(routeUpdatedAt, privacy: .public)#\(routeSourceDeviceID, privacy: .private) override=\(overrideValue, privacy: .public)@\(overrideUpdatedAt, privacy: .public)#\(overrideSourceDeviceID, privacy: .private) exp=\(overrideExpiresAt, privacy: .public) complication=\(shouldTransferComplication, privacy: .public)"
        )

        do {
            try session.updateApplicationContext(payload)
        } catch {
            Self.logger.error("updateApplicationContext failed: \(error.localizedDescription, privacy: .public)")
        }

        #if os(iOS)
        if shouldTransferComplication && session.isPaired && session.isWatchAppInstalled {
            session.transferCurrentComplicationUserInfo(payload)
        }
        #endif
    }

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        if let error {
            Self.logger.error(
                "activated state=\(activationState.rawValue, privacy: .public) error=\(error.localizedDescription, privacy: .public)"
            )
        } else {
            Self.logger.debug("activated state=\(activationState.rawValue, privacy: .public)")
        }
        guard activationState == .activated else { return }

        // Parse the counterpart context before hopping to main, then merge
        // incoming updates synchronously ahead of publishing our local state
        // so stale pre-sync local values never win an activation race.
        let received = Self.parsePayload(session.receivedApplicationContext)
        DispatchQueue.main.async {
            Self.applyParsedPayloadOnMain(received)
            let pendingComplication = self.consumePendingComplicationTransfer()
            self.publishLocalPreferences(transferComplication: pendingComplication)
        }
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    #endif

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let received = Self.parsePayload(applicationContext)
        DispatchQueue.main.async {
            Self.applyParsedPayloadOnMain(received)
        }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let received = Self.parsePayload(userInfo)
        DispatchQueue.main.async {
            Self.applyParsedPayloadOnMain(received)
        }
    }

    private func ensureStartedForSend() {
        lock.lock()
        let started = didStart
        lock.unlock()

        if !started {
            start()
        }
    }

    private func markPendingComplicationTransfer() {
        lock.lock()
        hasPendingComplicationTransfer = true
        lock.unlock()
    }

    private func consumePendingComplicationTransfer() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let pending = hasPendingComplicationTransfer
        hasPendingComplicationTransfer = false
        return pending
    }

    #if os(iOS)
    private func logWatchAppUnavailableOnce() {
        #if DEBUG
        lock.lock()
        let shouldLog = !didLogWatchAppUnavailable
        if shouldLog {
            didLogWatchAppUnavailable = true
        }
        lock.unlock()

        if shouldLog {
            Self.logger.debug(
                "skip publish: paired=\(self.session.isPaired, privacy: .public) installed=\(self.session.isWatchAppInstalled, privacy: .public)"
            )
        }
        #endif
    }

    private func resetWatchAppUnavailableLog() {
        lock.lock()
        didLogWatchAppUnavailable = false
        lock.unlock()
    }
    #endif

    private static func applyParsedPayloadOnMain(_ parsed: WatchSyncPayload) {
        logger.debug(
            "received route=\(parsed.routeValue ?? "nil", privacy: .public)@\(parsed.routeUpdatedAt, privacy: .public)#\(parsed.routeSourceDeviceID, privacy: .private) override=\(parsed.overrideValue ?? "nil", privacy: .public)@\(parsed.overrideUpdatedAt, privacy: .public)#\(parsed.overrideSourceDeviceID, privacy: .private) exp=\(parsed.overrideExpiresAt, privacy: .public)"
        )
        if let overrideValue = parsed.overrideValue {
            _ = SharedStore.applyIncomingOverrideValue(
                overrideValue,
                updatedAt: parsed.overrideUpdatedAt,
                sourceDeviceID: parsed.overrideSourceDeviceID,
                expiresAt: parsed.overrideExpiresAt
            )
        }
        if let routeValue = parsed.routeValue {
            _ = SharedStore.applyIncomingPrimaryRouteValue(
                routeValue,
                updatedAt: parsed.routeUpdatedAt,
                sourceDeviceID: parsed.routeSourceDeviceID
            )
        }
    }
}
#else
final class WatchPreferenceSync: @unchecked Sendable {
    static let shared = WatchPreferenceSync()

    private init() {}

    func start() {}

    func publishLocalPreferences(transferComplication _: Bool = false) {}
}
#endif

extension WatchPreferenceSync {
    static func parsePayload(_ payload: [String: Any]) -> WatchSyncPayload {
        WatchSyncPayload(
            overrideValue: payload[SharedStore.dayTypeOverrideKey] as? String,
            overrideUpdatedAt: decodeTimeInterval(payload[SharedStore.dayTypeOverrideUpdatedAtKey]),
            overrideExpiresAt: decodeTimeInterval(payload[SharedStore.dayTypeOverrideExpiresAtKey]),
            overrideSourceDeviceID: SharedStore.normalizedSourceDeviceID(
                payload[SharedStore.dayTypeOverrideSourceDeviceIDKey] as? String
            ),
            routeValue: payload[SharedStore.primaryRouteKey] as? String,
            routeUpdatedAt: decodeTimeInterval(payload[SharedStore.primaryRouteUpdatedAtKey]),
            routeSourceDeviceID: SharedStore.normalizedSourceDeviceID(
                payload[SharedStore.primaryRouteSourceDeviceIDKey] as? String
            )
        )
    }

    @discardableResult
    static func applyParsedPayload(
        _ parsed: WatchSyncPayload,
        to store: PreferenceStore
    ) -> (overrideApplied: Bool, routeApplied: Bool) {
        let overrideApplied = parsed.overrideValue.map {
            store.applyIncomingOverride(
                $0,
                revision: parsed.overrideUpdatedAt,
                source: parsed.overrideSourceDeviceID,
                expiresAt: parsed.overrideExpiresAt
            )
        } ?? false

        let routeApplied = parsed.routeValue.map {
            store.applyIncomingRoute(
                $0,
                revision: parsed.routeUpdatedAt,
                source: parsed.routeSourceDeviceID
            )
        } ?? false

        return (overrideApplied, routeApplied)
    }

    private static func decodeTimeInterval(_ value: Any?) -> TimeInterval {
        if let interval = value as? TimeInterval {
            return interval
        }
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        return 0
    }
}
