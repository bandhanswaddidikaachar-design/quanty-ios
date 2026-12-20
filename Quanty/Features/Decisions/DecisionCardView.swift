import SwiftUI

extension RiskLevel {
    var tint: Color {
        switch self {
        case .low: return Theme.success
        case .medium: return Theme.accentAmber
        case .high: return Color(hex: 0xFF8A4C)
        case .critical: return Theme.danger
        case .unknown: return Theme.accentCyan
        }
    }

    var symbol: String {
        switch self {
        case .low: return "checkmark.shield.fill"
        case .medium: return "exclamationmark.shield.fill"
        case .high: return "exclamationmark.triangle.fill"
        case .critical: return "xmark.octagon.fill"
        case .unknown: return "shield.lefthalf.filled"
        }
    }
}

struct DecisionCardView: View {
    let card: DecisionCard
    let isSubmitting: Bool
    let onSubmit: (ApprovalDecision, String) -> Void

    @State private var showSteer = false
    @State private var steerText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                riskBadge
                sourceBadge
                Spacer(minLength: 4)
                if let status = card.status, !status.isEmpty {
                    Text(status.uppercased())
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.textMuted)
                        .lineLimit(1)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(card.title)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(card.summary)
                    .font(.system(size: 14, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                if let kind = card.actionKind, !kind.isEmpty {
                    metaRow(label: "Action", value: kind)
                }
                if let target = card.target, !target.isEmpty {
                    metaRow(label: "Target", value: target)
                }
                if let expires = card.expiresAt, !expires.isEmpty {
                    metaRow(label: "Expires", value: Formatters.friendlyDate(expires))
                }
            }

            if !card.evidence.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("EVIDENCE")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.textMuted)
                        .kerning(0.6)
                    ForEach(card.evidence) { item in
                        evidenceRow(item)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.background.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Theme.border, lineWidth: 1)
                )
            }

            if showSteer {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Tell Quanty what to change before approving…", text: $steerText, axis: .vertical)
                        .lineLimit(2...4)
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(10)
                        .background(Theme.surfaceHigh)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Theme.border, lineWidth: 1)
                        )
                    Button {
                        let instruction = steerText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !instruction.isEmpty else { return }
                        onSubmit(.steer, instruction)
                    } label: {
                        Label("Send steer instruction", systemImage: "paperplane.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(QuantyPrimaryButtonStyle(tint: Theme.accentCyan))
                    .disabled(isSubmitting || steerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(steerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.55 : 1)
                }
            }

            HStack(spacing: 8) {
                Button {
                    onSubmit(.approve, "")
                } label: {
                    Group {
                        if isSubmitting {
                            ProgressView().tint(.white)
                        } else {
                            Label("Approve", systemImage: "checkmark")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                }
                .buttonStyle(QuantyPrimaryButtonStyle())
                .disabled(isSubmitting)

                Button {
                    onSubmit(.reject, "")
                } label: {
                    Label("Reject", systemImage: "xmark")
                        .frame(maxWidth: .infinity)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .buttonStyle(QuantyPrimaryButtonStyle(tint: Theme.danger))
                .disabled(isSubmitting)

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showSteer.toggle()
                    }
                } label: {
                    Label("Steer", systemImage: "slider.horizontal.3")
                        .frame(maxWidth: .infinity)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .buttonStyle(QuantySecondaryButtonStyle())
                .disabled(isSubmitting)
            }
        }
        .quantyCard()
    }

    private var riskBadge: some View {
        HStack(spacing: 5) {
            Image(systemName: card.risk.symbol)
                .font(.system(size: 10, weight: .bold))
            Text(card.risk.label)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .lineLimit(1)
        }
        .foregroundStyle(card.risk.tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(card.risk.tint.opacity(0.14))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(card.risk.tint.opacity(0.45), lineWidth: 1))
    }

    private var sourceBadge: some View {
        Text(displaySource(card.source))
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Theme.surfaceHigh)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Theme.border, lineWidth: 1))
    }

    private func displaySource(_ source: String) -> String {
        switch source {
        case "quantcode-bridge": return "QuantCode"
        case "quantos-ecosystem": return "Quantrinity"
        case "quanty-phone-control": return "Phone Control"
        case "freefall-bridge": return "FreeFall"
        case "hermes-mobile-app-connector": return "Mobile Connector"
        default: return source.replacingOccurrences(of: "-", with: " ").capitalized
        }
    }

    private func metaRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textMuted)
                .frame(width: 54, alignment: .leading)
            Text(value)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func evidenceRow(_ item: EvidenceItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(item.label)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
            if let detail = item.detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let urlString = item.url, let url = URL(string: urlString) {
                Link(destination: url) {
                    Text(urlString)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.accentCyan)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }
}
