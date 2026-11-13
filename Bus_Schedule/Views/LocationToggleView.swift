import SwiftUI
import BusScheduleCore

struct LocationToggleView: View {
    @Binding var location: Location
    var isCompact: Bool = false

    private var accentColor: Color {
        WidgetTheme.accentColor(for: location)
    }

    var body: some View {
        ZStack {
            GeometryReader { proxy in
                let segmentWidth = proxy.size.width / 2
                let xOffset = location == .phIINewCampus ? 0 : segmentWidth

                Capsule()
                    .fill(accentColor)
                    .frame(width: segmentWidth - 8, height: proxy.size.height - 8)
                    .offset(x: xOffset + 4, y: 4)
                    .shadow(color: accentColor.opacity(0.35), radius: 8, x: 0, y: 2)
                    .animation(.spring(response: 0.4, dampingFraction: 0.85), value: location)
            }

            HStack(spacing: 0) {
                segmentButton(title: BusScheduleStrings.phaseII, target: .phIINewCampus)
                segmentButton(title: BusScheduleStrings.phaseI, target: .phIParkingLot)
            }
        }
        .frame(height: isCompact ? 44 : 52)
        .background(GlassCapsuleBackground(fallbackStroke: .topHighlight))
        .clipShape(Capsule())
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .sensoryFeedback(.impact(weight: .medium), trigger: location)
    }

    private func segmentButton(title: String, target: Location) -> some View {
        Button {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                location = target
            }
        } label: {
            Text(title)
                .font(.system(size: isCompact ? 14 : 15, weight: .semibold))
                .foregroundColor(location == target ? .white : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    LocationToggleView(location: .constant(.phIINewCampus))
        .padding()
}
