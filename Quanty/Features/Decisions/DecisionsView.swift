import Combine
import SwiftUI

@MainActor
final class DecisionsViewModel: ObservableObject {
    @Published var cards: [DecisionCard] = []
    @Published var isLoading = false
    @Published var hasLoaded = false
    @Published var errorMessage: String?

    @Published var freeFallRuns: [FreeFallRun] = []
    @Published var freeFallError: String?
    @Published var isRipcordBusy = false
    @Published var ripcordMessage: String?

    @Published var submittingIDs: Set<String> = []

    func load(isSignedIn: Bool) async {
        guard isSignedIn else {
            cards = []
            freeFallRuns = []
            errorMessage = nil
            freeFallError = nil
            hasLoaded = false
            return
        }
        guard !isLoading else { return }
        isLoading = true
        defer {
            isLoading = false
            hasLoaded = true
        }

        do {
            cards = try await QuantyAPI.shared.fetchApprovals()
            errorMessage = nil
        } catch {
            cards = []
            errorMessage = error.localizedDescription
        }

        do {
            freeFallRuns = try await QuantyAPI.shared.fetchFreeFallRuns()
            freeFallError = nil
        } catch {
            freeFallRuns = []
            freeFallError = error.localizedDescription
        }
    }

    func submit(card: DecisionCard, decision: ApprovalDecision, note: String, appState: AppState) async {
        guard !submittingIDs.contains(card.id) else { return }
        submittingIDs.insert(card.id)
        defer { submittingIDs.remove(card.id) }
        do {
            let message = try await QuantyAPI.shared.submitDecision(card: card, decision: decision, note: note)
            cards.removeAll { $0.id == card.id }
            appState.toast = "\(decision.rawValue.capitalized): \(message)"
            await appState.refreshBadge()
        } catch {
            appState.toast = error.localizedDescription
        }
    }

    func ripcord(runID: String, appState: AppState) async {
        let trimmed = runID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isRipcordBusy else { return }
        isRipcordBusy = true
        defer { isRipcordBusy = false }
        ripcordMessage = nil
        do {
            let message = try await QuantyAPI.shared.ripcord(runID: trimmed)
            ripcordMessage = message
            appState.toast = message
            if let refreshed = try? await QuantyAPI.shared.fetchFreeFallRuns() {
                freeFallRuns = refreshed
                freeFallError = nil
            }
        } catch {
            freeFallError = error.localizedDescription
            appState.toast = error.localizedDescription
        }
    }
}

struct DecisionsView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var viewModel = DecisionsViewModel()
    @State private var manualRunID = ""
    @State private var confirmRunID: String?

    var body: some View {
        NavigationStack {
            ZStack {
                QuantyBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        if !appState.isSignedIn {
                            signInRequired
                        } else {
                            freeFallSection
                            approvalsSection
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .refreshable {
                    await viewModel.load(isSignedIn: appState.isSignedIn)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task(id: appState.isSignedIn) {
            await viewModel.load(isSignedIn: appState.isSignedIn)
        }
        .alert(
            "Pull the FreeFall ripcord?",
            isPresented: Binding(
                get: { confirmRunID != nil },
                set: { if !$0 { confirmRunID = nil } }
            )
        ) {
            Button("Pull ripcord", role: .destructive) {
                if let runID = confirmRunID {
                    confirmRunID = nil
                    Task { await viewModel.ripcord(runID: runID, appState: appState) }
                }
            }
            Button("Cancel", role: .cancel) {
                confirmRunID = nil
            }
        } message: {
            Text("This immediately stops run \(confirmRunID ?? "") and revokes its active approval tickets.")
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Decisions")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text("Approve, reject or steer structured approvals from your Quanty plugins.")
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            QuantyIconButton(systemName: "arrow.clockwise") {
                Task { await viewModel.load(isSignedIn: appState.isSignedIn) }
            }
        }
    }

    private var signInRequired: some View {
        QuantyEmptyState(
            icon: "checkmark.seal.fill",
            title: "Sign in to review decisions",
            message: "Decision Cards load live approvals from quantos-ecosystem, quantcode-bridge, quanty-phone-control and freefall-bridge.",
            actionTitle: "Sign in with QuantID"
        ) {
            appState.showSignInSheet = true
        }
    }

    // MARK: FreeFall ripcord

    private var freeFallSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuantySectionTitle(
                title: "FreeFall ripcord",
                subtitle: "Immediately stop an active run and revoke its HMAC approval tickets."
            )
            VStack(alignment: .leading, spacing: 12) {
                if let message = viewModel.ripcordMessage {
                    Label(message, systemImage: "checkmark.octagon.fill")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.success)
                }
                if let error = viewModel.freeFallError {
                    QuantyBanner(text: error, color: Theme.warning)
                }

                if !viewModel.freeFallRuns.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("RUNS FROM /v1/freefall/runs")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.textMuted)
                            .kerning(0.6)
                        ForEach(viewModel.freeFallRuns) { run in
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(run.isActive ? Theme.warning : Theme.textMuted)
                                    .frame(width: 8, height: 8)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(run.title ?? run.id)
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                    Text("\(run.status)\(run.mode.map { " · \($0)" } ?? "")")
                                        .font(.system(size: 11, design: .rounded))
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Button("Ripcord") {
                                    confirmRunID = run.id
                                }
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.danger)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Theme.danger.opacity(0.14))
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(Theme.danger.opacity(0.5), lineWidth: 1))
                                .disabled(viewModel.isRipcordBusy)
                            }
                            .padding(10)
                            .background(Theme.background.opacity(0.55))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }

                HStack(spacing: 8) {
                    TextField("Run ID", text: $manualRunID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(10)
                        .background(Theme.surfaceHigh)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Theme.border, lineWidth: 1)
                        )
                    Button {
                        confirmRunID = manualRunID.trimmingCharacters(in: .whitespacesAndNewlines)
                    } label: {
                        HStack(spacing: 6) {
                            if viewModel.isRipcordBusy {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "hand.raised.fill")
                            }
                            Text("Ripcord")
                        }
                    }
                    .buttonStyle(QuantyPrimaryButtonStyle(tint: Theme.danger))
                    .disabled(viewModel.isRipcordBusy || manualRunID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(manualRunID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.55 : 1)
                }
            }
            .quantyCard()
        }
    }

    // MARK: Approvals deck

    @ViewBuilder
    private var approvalsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                QuantySectionTitle(
                    title: "Approval deck",
                    subtitle: "Live payloads from /api/plugins/{plugin}/approvals."
                )
                if !viewModel.cards.isEmpty {
                    Text("\(viewModel.cards.count)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Theme.accent.opacity(0.25))
                        .clipShape(Capsule())
                }
            }

            if viewModel.isLoading && viewModel.cards.isEmpty && !viewModel.hasLoaded {
                ProgressView("Loading approvals…")
                    .tint(Theme.accent)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
            } else if let error = viewModel.errorMessage {
                QuantyEmptyState(
                    icon: "exclamationmark.triangle.fill",
                    title: "Could not load approvals",
                    message: error,
                    actionTitle: "Retry"
                ) {
                    Task { await viewModel.load(isSignedIn: true) }
                }
            } else if viewModel.cards.isEmpty {
                QuantyEmptyState(
                    icon: "checkmark.seal",
                    title: "No pending decisions",
                    message: "Every approval queue returned empty. New QuantCode, QuantMail, FreeFall and Phone Control approvals will appear here."
                )
            } else {
                ForEach(viewModel.cards) { card in
                    DecisionCardView(
                        card: card,
                        isSubmitting: viewModel.submittingIDs.contains(card.id)
                    ) { decision, note in
                        Task {
                            await viewModel.submit(card: card, decision: decision, note: note, appState: appState)
                        }
                    }
                }
            }
        }
    }
}
