// Visual Pro badge icon shown in the iOS About screen (unlit before purchase, lit gold when active).
// Exports: ProIconBadge.
// Dependencies: SwiftUI and Theme tokens.

import SwiftUI

struct ProIconBadge: View {
    let isLit: Bool
    var compact = false

    private static let litGradient = LinearGradient(
        colors: [
            Color(red: 0.99, green: 0.74, blue: 0.18),
            Color(red: 0.95, green: 0.45, blue: 0.12),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    var body: some View {
        HStack(spacing: compact ? 3 : 4) {
            Image(systemName: "sparkles")
                .font(.system(size: compact ? 9 : 11, weight: .bold))
            Text(verbatim: "PRO")
                .font(.system(size: compact ? 10 : 12, weight: .heavy, design: .rounded))
                .tracking(0.8)
        }
        .foregroundStyle(isLit ? Color.white : Theme.ink2.opacity(0.65))
        .padding(.horizontal, compact ? 7 : 10)
        .padding(.vertical, compact ? 3 : 5)
        .background {
            if isLit {
                Capsule().fill(Self.litGradient)
            } else {
                Capsule().fill(Theme.surface2)
            }
        }
        .overlay {
            Capsule()
                .strokeBorder(
                    isLit ? Color.white.opacity(0.35) : Theme.line,
                    lineWidth: 1
                )
        }
        .shadow(color: isLit ? Color.orange.opacity(0.45) : .clear, radius: compact ? 4 : 8, y: 2)
        .accessibilityLabel(isLit ? Text("HiBoss Pro active") : Text("HiBoss Pro not unlocked"))
    }
}
