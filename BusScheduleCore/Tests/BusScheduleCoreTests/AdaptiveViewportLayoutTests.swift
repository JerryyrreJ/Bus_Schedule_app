import CoreGraphics
import Testing
@testable import BusScheduleCore

@Suite("Adaptive viewport mode classification")
struct AdaptiveViewportLayoutTests {
    @Test("Classifies phone portrait, compact height, outer cover, landscape, tall unfolded, and book spread")
    func postureThresholds() {
        #expect(AdaptiveViewportMode.resolve(size: CGSize(width: 393, height: 852)) == .singleColumn(isCompact: false))
        #expect(AdaptiveViewportMode.resolve(size: CGSize(width: 375, height: 639)) == .singleColumn(isCompact: true))
        #expect(AdaptiveViewportMode.resolve(size: CGSize(width: 375, height: 640)) == .singleColumn(isCompact: false))
        #expect(AdaptiveViewportMode.resolve(size: CGSize(width: 466, height: 678)) == .singleColumn(isCompact: false))

        #expect(AdaptiveViewportMode.resolve(size: CGSize(width: 678, height: 466)) == .compactLandscape)
        #expect(AdaptiveViewportMode.resolve(size: CGSize(width: 580, height: 499)) == .compactLandscape)
        #expect(AdaptiveViewportMode.resolve(size: CGSize(width: 720, height: 499)) == .compactLandscape)

        #expect(AdaptiveViewportMode.resolve(size: CGSize(width: 580, height: 500)) == .tallExpanded)
        #expect(AdaptiveViewportMode.resolve(size: CGSize(width: 669, height: 951)) == .tallExpanded)
        #expect(AdaptiveViewportMode.resolve(size: CGSize(width: 719, height: 500)) == .tallExpanded)

        #expect(AdaptiveViewportMode.resolve(size: CGSize(width: 720, height: 500)) == .bookSpread)
        #expect(AdaptiveViewportMode.resolve(size: CGSize(width: 951, height: 669)) == .bookSpread)
    }
}
