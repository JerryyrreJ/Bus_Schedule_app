//
//  WidgetTheme.swift
//  BusScheduleCore
//
//  Centralized colors, route labels, and SF Symbol choices used across
//  iPhone widget views, watchOS app views, and watchOS complications.
//

import SwiftUI

public enum WidgetTheme {

    public static let busSymbol = "bus.fill"

    public static func routeLabel(for location: Location) -> String {
        location == .phIINewCampus ? BusScheduleStrings.phaseIIToPhaseI : BusScheduleStrings.phaseIToPhaseII
    }

    /// Compressed label for accessoryInline / corner / circular complications.
    public static func compactRouteLabel(for location: Location) -> String {
        location == .phIINewCampus ? BusScheduleStrings.compactPhaseIIToPhaseI : BusScheduleStrings.compactPhaseIToPhaseII
    }

    /// Numeric-only label for the rectangular complication header where the
    /// surrounding context already implies a campus shuttle.
    public static func minimalRouteLabel(for location: Location) -> String {
        location == .phIINewCampus ? BusScheduleStrings.minimalPhaseIIToPhaseI : BusScheduleStrings.minimalPhaseIToPhaseII
    }

    /// Space-free numeric route label (`2→1` / `1→2`) for tight inline slots
    /// where every glyph counts (especially watchOS top inline complications).
    public static func tightRouteLabel(for location: Location) -> String {
        location == .phIINewCampus ? "2→1" : "1→2"
    }

    /// Direction-coded accent. Matches NextBusView.accentColor.
    public static func accentColor(for location: Location) -> Color {
        location == .phIINewCampus ? .green : .blue
    }

    public static func countdownColor(for urgency: WidgetUrgency, location: Location) -> Color {
        switch urgency {
        case .normal:   return accentColor(for: location)
        case .warm:     return .orange
        case .critical: return .red
        }
    }

    /// Heavier weight when critical — survives Tinted Mode (which strips color
    /// but not weight) so the "leave now" signal still reads.
    public static func bigTimeWeight(for urgency: WidgetUrgency) -> Font.Weight {
        switch urgency {
        case .normal:   return .ultraLight
        case .warm:     return .thin
        case .critical: return .light
        }
    }

    public static func opposite(of location: Location) -> Location {
        location == .phIINewCampus ? .phIParkingLot : .phIINewCampus
    }
}
