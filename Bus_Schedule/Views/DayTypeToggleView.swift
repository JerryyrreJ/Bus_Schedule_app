import SwiftUI
import BusScheduleCore

struct DayTypeToggleView: View {
    @Binding var dayType: DayType
    var activeDayType: DayType? = nil
    var automaticDayType: DayType? = nil
    var isManualOverride: Bool = false
    var isCompact: Bool = false
    var onApplyToToday: ((DayType) -> Void)? = nil
    var onBackToToday: (() -> Void)? = nil
    var onResetToAuto: (() -> Void)? = nil

    @State private var isExpanded: Bool = false
    @State private var commitFeedbackToken: Int = 0

    private var effectiveActiveDayType: DayType {
        activeDayType ?? dayType
    }

    private var effectiveAutomaticDayType: DayType {
        automaticDayType ?? effectiveActiveDayType
    }

    private var isPreviewing: Bool {
        dayType != effectiveActiveDayType
    }

    private var accentColor: Color {
        if isPreviewing { return .orange }
        return isManualOverride ? .indigo : .secondary
    }

    var body: some View {
        VStack(spacing: isCompact ? 8 : 10) {
            if isPreviewing {
                previewActionStrip
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
            }

            if isExpanded {
                segmentedControl
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
            }

            bottomChipRow
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .animation(.spring(response: 0.38, dampingFraction: 0.85), value: isExpanded)
        .animation(.spring(response: 0.38, dampingFraction: 0.85), value: isPreviewing)
        .sensoryFeedback(.selection, trigger: dayType)
        .sensoryFeedback(.success, trigger: commitFeedbackToken)
    }

    // MARK: - Preview confirmation strip

    private var previewActionStrip: some View {
        let willRestoreAuto = dayType == effectiveAutomaticDayType

        return VStack(spacing: isCompact ? 6 : 8) {
            HStack(spacing: 5) {
                Image(systemName: "eye")
                    .font(.system(size: 10.5, weight: .semibold))
                Text(BusScheduleStrings.previewOnlyNote)
                    .font(.system(size: isCompact ? 11 : 11.5, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        isExpanded = false
                        if let onBackToToday {
                            onBackToToday()
                        } else {
                            dayType = effectiveActiveDayType
                        }
                    }
                } label: {
                    Text(BusScheduleStrings.backToToday)
                        .font(.system(size: isCompact ? 12 : 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 12)
                        .padding(.vertical, isCompact ? 6 : 7)
                        .background(GlassCapsuleBackground(fallbackStroke: .subtleBorder))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                if let onApplyToToday {
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            onApplyToToday(dayType)
                            isExpanded = false
                        }
                        commitFeedbackToken &+= 1
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: willRestoreAuto ? "arrow.uturn.backward" : "checkmark")
                                .font(.system(size: 10, weight: .bold))
                            Text(willRestoreAuto ? BusScheduleStrings.resetToAuto : BusScheduleStrings.applyToday)
                                .font(.system(size: isCompact ? 12 : 12.5, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 13)
                        .padding(.vertical, isCompact ? 6 : 7)
                        .background(Capsule().fill(Color.indigo))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Collapsed chip row

    private var bottomChipRow: some View {
        HStack(spacing: 8) {
            chipButton

            if isManualOverride && !isPreviewing, let onResetToAuto {
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        onResetToAuto()
                        isExpanded = false
                    }
                    commitFeedbackToken &+= 1
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 10, weight: .bold))
                        Text(BusScheduleStrings.resetToAuto)
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(Color.indigo)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.indigo.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
    }

    private var chipButton: some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: 6) {
                Text("\(modePrefix) · \(label(for: dayType))")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(accentColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(accentColor.opacity(0.65))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(GlassCapsuleBackground(fallbackStroke: .subtleBorder))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var modePrefix: String {
        if isPreviewing {
            return BusScheduleStrings.preview
        }
        return isManualOverride ? BusScheduleStrings.manual : BusScheduleStrings.auto
    }

    // MARK: - Expanded segmented

    private var segmentedControl: some View {
        let indicatorColor: Color = isPreviewing ? .orange : .indigo

        return ZStack {
            GeometryReader { proxy in
                let segmentWidth = proxy.size.width / 3
                let xOffset = CGFloat(index(of: dayType)) * segmentWidth

                Capsule()
                    .fill(indicatorColor)
                    .frame(width: segmentWidth - 8, height: proxy.size.height - 8)
                    .offset(x: xOffset + 4, y: 4)
                    .shadow(color: indicatorColor.opacity(0.32), radius: 8, x: 0, y: 2)
                    .animation(.spring(response: 0.4, dampingFraction: 0.85), value: dayType)
            }

            HStack(spacing: 0) {
                segmentButton(title: BusScheduleStrings.weekday, shortTitle: nil, target: .weekday)
                segmentButton(title: BusScheduleStrings.saturday, shortTitle: nil, target: .saturday)
                segmentButton(
                    title: BusScheduleStrings.sunHoliday,
                    shortTitle: BusScheduleStrings.holiday,
                    target: .sundayOrHoliday
                )
            }
        }
        .frame(height: isCompact ? 40 : 44)
        .background(GlassCapsuleBackground(fallbackStroke: .topHighlight))
        .clipShape(Capsule())
    }

    private func segmentButton(title: String, shortTitle: String?, target: DayType) -> some View {
        let isSelected = dayType == target
        let isTodayAuto = target == effectiveAutomaticDayType

        return Button {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                dayType = target
            }
        } label: {
            HStack(spacing: 4) {
                if isTodayAuto {
                    Circle()
                        .fill(isSelected ? Color.white.opacity(0.9) : Color.secondary.opacity(0.6))
                        .frame(width: 5, height: 5)
                }

                ViewThatFits(in: .horizontal) {
                    segmentText(title, selected: isSelected)
                        .fixedSize(horizontal: true, vertical: false)

                    if let shortTitle {
                        segmentText(shortTitle, selected: isSelected)
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    segmentText(shortTitle ?? title, selected: isSelected)
                        .minimumScaleFactor(0.75)
                }
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func segmentText(_ text: String, selected: Bool) -> some View {
        Text(text)
            .font(.system(size: isCompact ? 12.5 : 13, weight: .semibold))
            .foregroundColor(selected ? .white : .secondary)
            .lineLimit(1)
    }

    // MARK: - Helpers

    private func label(for type: DayType) -> String {
        switch type {
        case .weekday: return BusScheduleStrings.weekday
        case .saturday: return BusScheduleStrings.saturday
        case .sundayOrHoliday: return BusScheduleStrings.sunHoliday
        }
    }

    private func index(of type: DayType) -> Int {
        switch type {
        case .weekday: return 0
        case .saturday: return 1
        case .sundayOrHoliday: return 2
        }
    }
}

#Preview {
    DayTypeToggleView(dayType: .constant(.weekday))
        .padding()
}
