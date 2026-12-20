import SwiftUI

struct ChatView: View {
    @EnvironmentObject private var appState: AppState
    @State private var isLoading = true
    @State private var progress: Double = 0
    @State private var errorMessage: String?
    @State private var reloadToken = 0

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                VStack(spacing: 0) {
                    chatHeader
                    ZStack {
                        QuantyWebView(
                            url: appState.chatURL,
                            resetToken: appState.webResetToken,
                            reloadToken: reloadToken,
                            isLoading: $isLoading,
                            progress: $progress,
                            errorMessage: $errorMessage,
                            onSessionCookiesChanged: {
                                Task { @MainActor in
                                    appState.refreshAuthState()
                                }
                            }
                        )
                        .opacity(errorMessage == nil ? 1 : 0)

                        if isLoading && progress < 1 && errorMessage == nil {
                            ProgressView()
                                .tint(Theme.accent)
                        }

                        if let errorMessage {
                            QuantyEmptyState(
                                icon: "wifi.exclamationmark",
                                title: "Quanty could not load",
                                message: errorMessage,
                                actionTitle: "Retry"
                            ) {
                                self.errorMessage = nil
                                reloadToken += 1
                            }
                            .padding(20)
                        }
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var chatHeader: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                QuantyWordmark(markSize: 30, showTagline: false)
                Spacer(minLength: 4)
                connectionPill
                QuantyIconButton(systemName: "mic.fill", tint: Theme.accentCyan) {
                    appState.showVoiceSheet = true
                }
                QuantyIconButton(systemName: "arrow.clockwise") {
                    reloadToken += 1
                }
                QuantyIconButton(systemName: appState.isSignedIn ? "person.crop.circle.badge.checkmark" : "person.crop.circle") {
                    appState.showSignInSheet = true
                }
            }

            if !appState.isSignedIn {
                HStack(spacing: 8) {
                    Image(systemName: "person.badge.key.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.accentCyan)
                    Text("Sign in with QuantID to unlock Feed, Brain and Decisions.")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button("Sign in") {
                        appState.showSignInSheet = true
                    }
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.accent)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Theme.border, lineWidth: 1)
                )
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(Theme.background.opacity(0.96))
    }

    private var connectionPill: some View {
        Group {
            if appState.isProbingHost && appState.hostStatus == nil {
                StatusPill(text: "Checking", color: Theme.textMuted)
            } else if let status = appState.hostStatus {
                if status.reachable {
                    StatusPill(text: "Host online", color: Theme.success)
                } else {
                    StatusPill(text: "Offline", color: Theme.danger)
                }
            } else {
                StatusPill(text: "Quanty", color: Theme.accent)
            }
        }
        .onTapGesture {
            Task { await appState.refreshHostStatus() }
        }
    }
}
