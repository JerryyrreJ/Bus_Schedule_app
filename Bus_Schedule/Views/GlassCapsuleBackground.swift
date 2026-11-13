//
//  GlassCapsuleBackground.swift
//  Bus_Schedule
//
//  Shared capsule surface adopting iOS 26 Liquid Glass with an
//  ultraThinMaterial fallback for earlier OS releases.
//

import SwiftUI

struct GlassCapsuleBackground: View {
    enum FallbackStroke {
        case none
        case subtleBorder
        case topHighlight
    }

    var fallbackStroke: FallbackStroke = .none

    var body: some View {
        if #available(iOS 26.0, *) {
            Capsule()
                .fill(.clear)
                .glassEffect(.regular, in: Capsule())
        } else {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay {
                    switch fallbackStroke {
                    case .none:
                        EmptyView()
                    case .subtleBorder:
                        Capsule()
                            .strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1)
                    case .topHighlight:
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.6), Color.white.opacity(0.1)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1
                            )
                    }
                }
        }
    }
}
