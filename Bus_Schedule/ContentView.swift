//
//  ContentView.swift
//  Bus_Schedule
//
//  Created by 卢浩然 on 2024/11/11.
//

import SwiftUI
import UIKit
import BusScheduleCore

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var location: Location
    @State private var activeDayType: DayType
    @State private var automaticDayType: DayType
    @State private var isGlobalManualOverride: Bool
    @State private var campusDayStart: Date
    @State private var previewDayType: DayType? = nil
    @State private var backgroundedAt: Date? = nil
    @State private var isTimetablePresented: Bool = false
    @StateObject private var reminderScheduler: LocalBusReminderScheduler
    private let referenceDateOverride: Date?
    private let usesLiveStore: Bool

    private static let previewAutoResetInterval: TimeInterval = 60

    init() {
        let now = Date()
        _location = State(initialValue: SharedStore.readPrimaryRoute())
        let effective = DayType.effective(for: now)
        _activeDayType = State(initialValue: effective.dayType)
        _automaticDayType = State(initialValue: DayType.automatic(for: now))
        _isGlobalManualOverride = State(initialValue: effective.isManualOverride)
        _campusDayStart = State(initialValue: Schedule.campusCalendar.startOfDay(for: now))
        _reminderScheduler = StateObject(wrappedValue: LocalBusReminderScheduler())
        referenceDateOverride = nil
        usesLiveStore = true
    }

    #if DEBUG
    init(
        previewLocation: Location,
        previewDayType: DayType,
        previewIsManualOverride: Bool = false,
        previewDate: Date,
        previewDefaults: UserDefaults = .standard
    ) {
        _location = State(initialValue: previewLocation)
        _activeDayType = State(initialValue: previewDayType)
        _automaticDayType = State(initialValue: DayType.automatic(for: previewDate))
        _isGlobalManualOverride = State(initialValue: previewIsManualOverride)
        _campusDayStart = State(initialValue: Schedule.campusCalendar.startOfDay(for: previewDate))
        _reminderScheduler = StateObject(wrappedValue: LocalBusReminderScheduler(defaults: previewDefaults))
        referenceDateOverride = previewDate
        usesLiveStore = false
    }
    #endif

    private var displayedDayType: DayType {
        previewDayType ?? activeDayType
    }

    private var isPreviewingOtherDay: Bool {
        guard let previewDayType else { return false }
        return previewDayType != activeDayType
    }

    private var locationBinding: Binding<Location> {
        Binding(
            get: { location },
            set: { newValue in
                location = newValue
                if usesLiveStore {
                    SharedStore.writePrimaryRoute(newValue)
                }
            }
        )
    }

    /// Selecting a different day type only previews it inside the app without
    /// modifying Widgets or Apple Watch. Persisting a global override requires
    /// explicitly tapping "Apply Today".
    private var dayTypePreviewBinding: Binding<DayType> {
        Binding(
            get: { displayedDayType },
            set: { newValue in
                previewDayType = (newValue == activeDayType) ? nil : newValue
            }
        )
    }

    private var routeLabel: String {
        WidgetTheme.routeLabel(for: location)
    }

    var body: some View {
        GeometryReader { viewport in
            switch AdaptiveViewportMode.resolve(size: viewport.size) {
            case let .singleColumn(isCompact):
                singleColumnBody(viewport: viewport.size, isCompact: isCompact)

            case .bookSpread:
                bookSpreadBody(viewport: viewport.size)

            case .tallExpanded:
                tallExpandedBody(viewport: viewport.size)

            case .compactLandscape:
                compactLandscapeBody(viewport: viewport.size)
            }
        }
        .background(Color(uiColor: .systemBackground))
        .sheet(isPresented: $isTimetablePresented) {
            TimetableSheetView(
                location: locationBinding,
                activeDayType: activeDayType,
                automaticDayType: automaticDayType,
                initialDayType: displayedDayType,
                referenceDateOverride: referenceDateOverride
            )
        }
        .onAppear {
            guard usesLiveStore else { return }
            syncLiveState()
        }
        .task(id: campusDayStart) {
            guard usesLiveStore else { return }
            let target = SharedStore.nextStartOfDay(after: campusDayStart)
            while !Task.isCancelled {
                let remaining = target.timeIntervalSinceNow
                guard remaining > 0 else { break }
                try? await Task.sleep(for: .seconds(min(remaining, 3600)))
            }
            guard !Task.isCancelled else { return }
            let now = Date()
            previewDayType = nil
            applyEffectiveDayType(referenceDate: now)
            await reminderScheduler.refresh(referenceDate: now)
        }
        .onChange(of: scenePhase) { _, newValue in
            guard usesLiveStore else { return }
            switch newValue {
            case .background:
                backgroundedAt = Date()
            case .active:
                if let leftAt = backgroundedAt,
                   Date().timeIntervalSince(leftAt) >= Self.previewAutoResetInterval {
                    previewDayType = nil
                }
                backgroundedAt = nil
                syncLiveState()
            default:
                break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification).receive(on: RunLoop.main)) { _ in
            guard usesLiveStore else { return }
            previewDayType = nil
            applyEffectiveDayType()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            guard usesLiveStore else { return }
            previewDayType = nil
            applyEffectiveDayType()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange).receive(on: RunLoop.main)) { _ in
            guard usesLiveStore else { return }
            previewDayType = nil
            applyEffectiveDayType()
        }
        .onReceive(NotificationCenter.default.publisher(for: .primaryRouteDidChange).receive(on: RunLoop.main)) { _ in
            guard usesLiveStore else { return }
            applyRoutePreference()
        }
        .onReceive(NotificationCenter.default.publisher(for: .dayTypeOverrideDidChange).receive(on: RunLoop.main)) { _ in
            guard usesLiveStore else { return }
            // Fired when a synced override arrives from the widget or Watch.
            // Clear any transient local preview and reflect the active override.
            previewDayType = nil
            applyEffectiveDayType()
        }
    }

    // MARK: - Single Column (Phone / iPhone Duo Outer Cover / Narrow Split View)

    private func singleColumnBody(viewport: CGSize, isCompact: Bool) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                header(isCompact: isCompact, showsTimetableButton: true)
                    .padding(.top, isCompact ? 10 : 20)
                    .padding(.horizontal, isCompact ? 20 : 24)

                LocationToggleView(location: locationBinding, isCompact: isCompact)
                    .padding(.top, isCompact ? 12 : 20)
                    .padding(.horizontal, isCompact ? 16 : 20)

                NextBusView(
                    location: location,
                    dayType: displayedDayType,
                    isCompact: isCompact,
                    referenceDateOverride: referenceDateOverride
                )
                .padding(.top, isCompact ? 18 : 32)
                .padding(.horizontal, isCompact ? 20 : 24)

                Spacer(minLength: isCompact ? 12 : 20)

                if !isPreviewingOtherDay {
                    BusReminderButton(
                        location: location,
                        dayType: activeDayType,
                        scheduler: reminderScheduler,
                        isCompact: isCompact,
                        referenceDateOverride: referenceDateOverride
                    )
                    .padding(.horizontal, isCompact ? 16 : 20)
                    .padding(.bottom, isCompact ? 8 : 12)
                }

                dayTypeToggle(isCompact: isCompact)
                    .padding(.horizontal, isCompact ? 16 : 20)
                    .padding(.bottom, isCompact ? 12 : 20)
            }
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity, minHeight: viewport.height, alignment: .top)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    // MARK: - Book Spread (iPhone Duo Unfolded Inner Display & Wide Regular Windows)

    private func bookSpreadBody(viewport: CGSize) -> some View {
        let isTightHeight = viewport.height < 640
        let verticalPadding: CGFloat = isTightHeight ? 16 : 24
        let innerHeight = max(0, viewport.height - verticalPadding * 2)

        return HStack(alignment: .top, spacing: 0) {
            // Left Page: Primary Campus Departure Board
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    header(isCompact: false)
                        .padding(.horizontal, 4)

                    LocationToggleView(location: locationBinding, isCompact: isTightHeight)
                        .padding(.top, isTightHeight ? 14 : 20)

                    Spacer(minLength: isTightHeight ? 16 : 28)

                    NextBusView(
                        location: location,
                        dayType: displayedDayType,
                        isCompact: false,
                        heroFontSize: isTightHeight ? 80 : 88,
                        sectionSpacing: isTightHeight ? 20 : 28,
                        referenceDateOverride: referenceDateOverride
                    )
                    .padding(.horizontal, 4)

                    Spacer(minLength: isTightHeight ? 16 : 28)

                    if !isPreviewingOtherDay {
                        BusReminderButton(
                            location: location,
                            dayType: activeDayType,
                            scheduler: reminderScheduler,
                            isCompact: isTightHeight,
                            referenceDateOverride: referenceDateOverride
                        )
                        .padding(.bottom, isTightHeight ? 8 : 12)
                    }

                    dayTypeToggle(isCompact: isTightHeight)
                }
                .frame(maxWidth: 440, minHeight: innerHeight, alignment: .top)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Center Fold Crease Safe Gutter (Exact 50% Midline)
            HingeSpineDivider()

            // Right Page: Live Return Status + Paired Timetable Booklet
            DuoCompanionBoard(
                location: locationBinding,
                dayType: displayedDayType,
                expandsVertically: true,
                isPreviewOnly: isPreviewingOtherDay,
                referenceDateOverride: referenceDateOverride
            )
            .frame(maxWidth: 450, maxHeight: .infinity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, verticalPadding)
        .frame(maxWidth: 1080, maxHeight: .infinity)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Tall Expanded (iPhone Duo Rotated Vertical / Tabletop Stand & 2/3 Split)

    private func tallExpandedBody(viewport: CGSize) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    header(isCompact: false)
                        .padding(.horizontal, 4)

                    LocationToggleView(location: locationBinding, isCompact: false)
                        .padding(.top, 14)

                    NextBusView(
                        location: location,
                        dayType: displayedDayType,
                        isCompact: false,
                        heroFontSize: 76,
                        sectionSpacing: 18,
                        referenceDateOverride: referenceDateOverride
                    )
                    .padding(.top, 18)
                    .padding(.horizontal, 4)

                    VStack(spacing: 8) {
                        if !isPreviewingOtherDay {
                            BusReminderButton(
                                location: location,
                                dayType: activeDayType,
                                scheduler: reminderScheduler,
                                isCompact: true,
                                referenceDateOverride: referenceDateOverride
                            )
                        }

                        dayTypeToggle(isCompact: true)
                    }
                    .padding(.top, 16)
                }

                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(height: 0.5)
                    .padding(.vertical, 16)

                DuoCompanionBoard(
                    location: locationBinding,
                    dayType: displayedDayType,
                    expandsVertically: false,
                    isPreviewOnly: isPreviewingOtherDay,
                    referenceDateOverride: referenceDateOverride
                )
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 18)
            .frame(maxWidth: 540)
            .frame(maxWidth: .infinity, minHeight: viewport.height, alignment: .top)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    // MARK: - Compact Landscape (Phone / Outer Cover Landscape)

    private func compactLandscapeBody(viewport: CGSize) -> some View {
        let verticalPadding: CGFloat = 12
        let innerHeight = max(0, viewport.height - verticalPadding * 2)

        return ScrollView(.vertical, showsIndicators: false) {
            HStack(alignment: .top, spacing: 24) {
                VStack(spacing: 0) {
                    header(
                        isCompact: true,
                        showsTimetableButton: true,
                        iconOnlyTimetableButton: true
                    )
                    .padding(.horizontal, 4)

                    LocationToggleView(location: locationBinding, isCompact: true)
                        .padding(.top, 10)

                    Spacer(minLength: 10)

                    NextBusView(
                        location: location,
                        dayType: displayedDayType,
                        isCompact: true,
                        heroFontSize: 60,
                        sectionSpacing: 14,
                        showsUpcoming: false,
                        referenceDateOverride: referenceDateOverride
                    )
                    .padding(.horizontal, 4)

                    Spacer(minLength: 4)
                }
                .frame(maxWidth: .infinity, minHeight: innerHeight, alignment: .top)

                CompactLandscapeCompanionColumn(
                    location: locationBinding,
                    dayType: displayedDayType,
                    activeDayType: activeDayType,
                    automaticDayType: automaticDayType,
                    isManualOverride: isGlobalManualOverride,
                    reminderScheduler: reminderScheduler,
                    dayTypeBinding: dayTypePreviewBinding,
                    onApplyToToday: applyDayTypeToToday,
                    onBackToToday: exitPreview,
                    onResetToAuto: resetOverrideToAuto,
                    referenceDateOverride: referenceDateOverride
                )
                .frame(maxWidth: .infinity, minHeight: innerHeight, alignment: .top)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: 860)
            .frame(maxWidth: .infinity, minHeight: viewport.height, alignment: .top)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    // MARK: - Header & Shared Controls

    private func header(
        isCompact: Bool,
        showsTimetableButton: Bool = false,
        iconOnlyTimetableButton: Bool = false
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(BusScheduleStrings.campusShuttle)
                    .font(.system(size: isCompact ? 12 : 13, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(routeLabel)
                    .font(.system(size: isCompact ? 22 : 26, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .animation(.easeInOut(duration: 0.25), value: location)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if showsTimetableButton {
                Button {
                    isTimetablePresented = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "list.bullet.rectangle.portrait")
                            .font(.system(size: isCompact ? 13 : 14, weight: .semibold))
                        if !iconOnlyTimetableButton {
                            Text(BusScheduleStrings.timetable)
                                .font(.system(size: isCompact ? 12.5 : 13.5, weight: .semibold))
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, iconOnlyTimetableButton ? 10 : (isCompact ? 11 : 13))
                    .padding(.vertical, isCompact ? 7 : 8.5)
                    .background(GlassCapsuleBackground(fallbackStroke: .subtleBorder))
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(BusScheduleStrings.fullSchedule)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func dayTypeToggle(isCompact: Bool) -> some View {
        DayTypeToggleView(
            dayType: dayTypePreviewBinding,
            activeDayType: activeDayType,
            automaticDayType: automaticDayType,
            isManualOverride: isGlobalManualOverride,
            isCompact: isCompact,
            onApplyToToday: applyDayTypeToToday,
            onBackToToday: exitPreview,
            onResetToAuto: resetOverrideToAuto
        )
    }

    private func applyDayTypeToToday(_ target: DayType) {
        let reference = referenceDateOverride ?? Date()
        let auto = DayType.automatic(for: reference)
        activeDayType = target
        isGlobalManualOverride = (target != auto)
        previewDayType = nil
        if usesLiveStore {
            SharedStore.writeOverride(target == auto ? nil : target, sourceDate: reference)
        }
    }

    private func resetOverrideToAuto() {
        let reference = referenceDateOverride ?? Date()
        let auto = DayType.automatic(for: reference)
        activeDayType = auto
        isGlobalManualOverride = false
        previewDayType = nil
        if usesLiveStore {
            SharedStore.writeOverride(nil, sourceDate: reference)
        }
    }

    private func exitPreview() {
        previewDayType = nil
    }

    /// Resolve the effective day type from (persisted override) → (auto for today).
    /// Self-heal: if the override now matches what auto-detection would return,
    /// clear it so the chip naturally flips back to "Auto · …".
    private func applyEffectiveDayType(referenceDate: Date = Date()) {
        SharedStore.selfHealOverride(for: referenceDate)
        let resolved = DayType.effective(for: referenceDate)
        activeDayType = resolved.dayType
        automaticDayType = DayType.automatic(for: referenceDate)
        isGlobalManualOverride = resolved.isManualOverride
        campusDayStart = Schedule.campusCalendar.startOfDay(for: referenceDate)
    }

    private func applyRoutePreference() {
        location = SharedStore.readPrimaryRoute()
    }

    private func syncLiveState() {
        SharedStore.startWatchSync()
        applyRoutePreference()
        applyEffectiveDayType()
        Task { await reminderScheduler.refresh() }
    }
}

#if DEBUG
private func duoPreviewDate(hour: Int, minute: Int, second: Int = 18) -> Date {
    Schedule.campusCalendar.date(
        from: DateComponents(year: 2026, month: 5, day: 6, hour: hour, minute: minute, second: second)
    ) ?? .now
}

#Preview("Standard iPhone") {
    ContentView(
        previewLocation: .phIINewCampus,
        previewDayType: .weekday,
        previewDate: duoPreviewDate(hour: 17, minute: 35)
    )
}

#Preview("iPhone Duo · Outer Cover", traits: .fixedLayout(width: 466, height: 678)) {
    ContentView(
        previewLocation: .phIINewCampus,
        previewDayType: .weekday,
        previewDate: duoPreviewDate(hour: 8, minute: 12)
    )
}

#Preview("iPhone Duo · Book Open", traits: .fixedLayout(width: 951, height: 669)) {
    ContentView(
        previewLocation: .phIINewCampus,
        previewDayType: .weekday,
        previewDate: duoPreviewDate(hour: 8, minute: 12)
    )
}

#Preview("iPhone Duo · Tall Unfolded", traits: .fixedLayout(width: 669, height: 951)) {
    ContentView(
        previewLocation: .phIINewCampus,
        previewDayType: .weekday,
        previewDate: duoPreviewDate(hour: 17, minute: 35)
    )
}
#endif
