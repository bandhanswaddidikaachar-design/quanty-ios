import SwiftUI

/// Quanty orbit-Q mark drawn natively so it stays crisp at any size.
struct QuantyMarkView: View {
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x171B3E), Color(hex: 0x070812)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .stroke(Theme.prism, lineWidth: max(1, size * 0.035))
                )
            Ellipse()
                .stroke(Theme.accentCyan.opacity(0.85), lineWidth: max(1, size * 0.045))
                .frame(width: size * 0.82, height: size * 0.36)
                .rotationEffect(.degrees(-24))
                .offset(y: size * 0.10)
            Text("Q")
                .font(.system(size: size * 0.50, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.prism)
                .offset(y: -size * 0.02)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct QuantyWordmark: View {
    var markSize: CGFloat = 40
    var showTagline: Bool = true

    var body: some View {
        HStack(spacing: 12) {
            QuantyMarkView(size: markSize)
            VStack(alignment: .leading, spacing: 1) {
                Text("Quanty")
                    .font(.system(size: markSize * 0.52, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                if showTagline {
                    Text("by Quantrinity")
                        .font(.system(size: markSize * 0.28, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Quanty by Quantrinity")
    }
}
