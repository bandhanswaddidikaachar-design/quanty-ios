import Combine
import SwiftUI

@MainActor
final class FeedViewModel: ObservableObject {
    @Published var routines: [RoutineJob] = []
    @Published var connections: [EcosystemConnection] = []
    @Published var routineError: String?
    @Published var connectionError: String?
    @Published var isLoading = false
    @Published var lastUpdated: Date?

    func load(isSignedIn: Bool) async {
        guard isSignedIn else {
            routines = []
            connections = []
            routineError = nil
            connectionError = nil
            lastUpdated = nil
            return
        }
        guard !isLoading else { return }
        isLoading = true
        defer {
            isLoading = false
            lastUpdated = Date()
        }

        async let routinesRequest = QuantyAPI.shared.fetchRoutines()
        async let connectionsRequest = QuantyAPI.shared.fetchConnections()

        do {
            routines = try await routinesRequest
            routineError = nil
        } catch {
            routines = []
            routineError = error.localizedDescription
        }
        do {
            connections = try await connectionsRequest
            connectionError = nil
        } catch {
            connections = []
            connectionError = error.localizedDescription
        }
    }

    var briefingRoutines: [RoutineJob] {
        let keywords = ["brief", "morning", "digest", "daily", "summary"]
        return routines.filter { job in
            let haystack = "\(job.name) \(job.prompt ?? "")".lowercased()
            return keywords.contains { haystack.contains($0) }
        }
    }

    var quantMailConnection: EcosystemConnection? {
        connections.first { $0.id.contains("mail") || $0.name.lowercased().contains("quantmail") }
    }
}

struct FeedView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var viewModel = FeedViewModel()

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
                            content
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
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
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Feed")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text("Briefings, routine digests and QuantMail signals from your Quanty host.")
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
            icon: "sun.max.fill",
            title: "Sign in for your Feed",
            message: "Feed loads real routines and QuantMail connection status from quanty.quantrinity.in. Sign in with QuantID to connect.",
            actionTitle: "Sign in with QuantID"
        ) {
            appState.showSignInSheet = true
        }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.isLoading && viewModel.routines.isEmpty && viewModel.connections.isEmpty && viewModel.routineError == nil && viewModel.connectionError == nil {
            ProgressView("Loading your Feed…")
                .tint(Theme.accent)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        } else {
            briefingSection
            routinesSection
            quantMailSection
            ecosystemSection
            if let updated = viewModel.lastUpdated {
                Text("Updated \(Formatters.relative(updated))")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.textMuted)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
    }

    private var briefingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuantySectionTitle(title: "Morning briefing", subtitle: "Routines typed as briefing, digest or daily summary on this host.")
            if let error = viewModel.routineError {
                QuantyBanner(text: error)
            } else if viewModel.isLoading && viewModel.routines.isEmpty {
                placeholderCard("Checking schedules…")
            } else if viewModel.briefingRoutines.isEmpty {
                QuantyEmptyState(
                    icon: "doc.text.magnifyingglass",
                    title: "No briefing routine yet",
                    message: "No scheduled briefing or digest routine was returned by /api/cron/jobs on this host."
                )
            } else {
                ForEach(viewModel.briefingRoutines) { job in
                    RoutineRow(job: job, highlight: true)
                }
            }
        }
    }

    private var routinesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuantySectionTitle(title: "Routine digests", subtitle: "Live schedule and last-run status from GET /api/cron/jobs.")
            if viewModel.routines.isEmpty {
                if viewModel.routineError == nil && !viewModel.isLoading {
                    placeholderCard("No routines are configured on this host yet.")
                }
            } else {
                ForEach(viewModel.routines) { job in
                    RoutineRow(job: job, highlight: false)
                }
            }
        }
    }

    private var quantMailSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuantySectionTitle(title: "QuantMail highlights", subtitle: "Connection health reported by Quantrinity ecosystem connections.")
            if let error = viewModel.connectionError {
                QuantyBanner(text: error)
            } else if let mail = viewModel.quantMailConnection {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "envelope.fill")
                            .foregroundStyle(Theme.accentCyan)
                        Text(mail.name)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        StatusPill(text: mail.displayStatus, color: mail.isHealthy ? Theme.success : Theme.warning)
                    }
                    if let detail = mail.detail {
                        Text(detail)
                            .font(.system(size: 13, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    if !mail.scopes.isEmpty {
                        Text("Scopes: \(mail.scopes.joined(separator: ", "))")
                            .font(.system(size: 12, design: .rounded))
                            .foregroundStyle(Theme.textMuted)
                    }
                    Text("Message digests appear here when the Quanty host exposes a QuantMail summary endpoint.")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(Theme.textMuted)
                }
                .quantyCard()
            } else if !viewModel.isLoading {
                placeholderCard("QuantMail was not listed in the connections response.")
            } else {
                placeholderCard("Checking QuantMail…")
            }
        }
    }

    private var ecosystemSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuantySectionTitle(title: "Quantrinity apps", subtitle: "Live connection status from GET /api/plugins/quantos-ecosystem/connections.")
            if let error = viewModel.connectionError {
                QuantyBanner(text: error)
            } else if viewModel.connections.isEmpty {
                if !viewModel.isLoading {
                    placeholderCard("No Quantrinity connections were returned by this host.")
                }
            } else {
                VStack(spacing: 8) {
                    ForEach(viewModel.connections) { connection in
                        HStack(spacing: 10) {
                            Circle()
                                .fill(connection.isHealthy ? Theme.success : (connection.isDisconnected ? Theme.danger : Theme.warning))
                                .frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(connection.name)
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Theme.textPrimary)
                                Text(connection.detail ?? connection.displayStatus)
                                    .font(.system(size: 12, design: .rounded))
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 4)
                            StatusPill(text: connection.displayStatus, color: connection.isHealthy ? Theme.success : Theme.warning)
                        }
                        .quantyCard()
                    }
                }
            }
        }
    }

    private func placeholderCard(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, design: .rounded))
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .quantyCard()
    }
}

private struct RoutineRow: View {
    let job: RoutineJob
    let highlight: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: highlight ? "sunrise.fill" : "clock.arrow.circlepath")
                    .foregroundStyle(highlight ? Theme.accentAmber : Theme.accent)
                Text(job.name)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 4)
                if !job.enabled {
                    StatusPill(text: "Paused", color: Theme.textMuted)
                } else if let status = job.status {
                    StatusPill(text: status.capitalized, color: Theme.success)
                }
            }
            if let prompt = job.prompt, !prompt.isEmpty {
                Text(prompt)
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(3)
            }
            HStack(spacing: 12) {
                if let schedule = job.schedule {
                    Label(schedule, systemImage: "repeat")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.textMuted)
                }
                if let next = job.nextRunAt {
                    Label(Formatters.friendlyDate(next), systemImage: "arrow.right.circle")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.textMuted)
                }
            }
        }
        .quantyCard()
    }
}
