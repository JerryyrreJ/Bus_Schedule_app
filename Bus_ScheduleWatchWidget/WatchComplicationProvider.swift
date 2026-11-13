//
//  WatchComplicationProvider.swift
//  Bus_ScheduleWatchWidget
//
//  A watch-specific provider with bounded countdown/state-change entries and
//  a reload request when those entries end.
//

import Foundation
import WidgetKit
import BusScheduleCore

struct WatchComplicationProvider: TimelineProvider {
    typealias Entry = ShuttleEntry

    func placeholder(in context: Context) -> ShuttleEntry {
        ShuttleProvider.placeholderEntry()
    }

    func getSnapshot(in context: Context, completion: @escaping (ShuttleEntry) -> Void) {
        completion(ShuttleProvider.snapshot(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ShuttleEntry>) -> Void) {
        completion(ShuttleProvider.makeComplicationTimeline(
            from: Date(),
            primaryRoute: SharedStore.readPrimaryRoute(),
            resolveDayType: { DayType.effective(for: $0) }
        ))
    }
}

