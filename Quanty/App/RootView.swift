import SwiftUI

struct RootView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var connector: MobileConnectorService

    var body: some View {
        ZStack {
            QuantyBackground()
            Group {
                switch appState.selectedTab {
                case .chat:
                    ChatView()
                case .feed:
                    FeedView()
                case .brain:
                    BrainView()
                case .decisions:
                    DecisionsView()
                case .apps:
                    AppsCodeView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            QuantyTabBar(selected: $appState.selectedTab, decisionBadge: appState.approvalBadge)
        }
        .overlay(alignment: .top) {
            toastOverlay
        }
        .sheet(isPresented: $appState.showSignInSheet) {
            SignInSheet()
                .environmentObject(appState)
                .environmentObject(connector)
        }
        .sheet(isPresented: $appState.showVoiceSheet) {
            VoiceModeView()
        }
        .sheet(item: $appState.pendingPairing) { payload in
            PairingSheet(payload: payload)
                .environmentObject(appState)
                .environmentObject(connector)
        }
        .onChange(of: appState.selectedTab) { _, _ in
            Task { await appState.refreshBadge() }
        }
    }

    @ViewBuilder
    private var toastOverlay: some View {
        if let toast = appState.toast {
            Text(toast)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.surfaceHigh)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Theme.border, lineWidth: 1))
                .shadow(color: Color.black.opacity(0.4), radius: 12, y: 6)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: toast) {
                    try? await Task.sleep(nanoseconds: 2_800_000_000)
                    if appState.toast == toast {
                        appState.toast = nil
                    }
                }
        }
    }
}

struct QuantyTabBar: View {
    @Binding var selected: AppTab
    let decisionBadge: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases) { tab in
                Button {
                    selected = tab
                } label: {
                    VStack(spacing: 4) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: tab.systemImage)
                                .font(.system(size: 18, weight: .semibold))
                                .frame(width: 44, height: 26)
                            if tab == .decisions && decisionBadge > 0 {
                                Text("\(min(decisionBadge, 99))")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Theme.danger)
                                    .clipShape(Capsule())
                                    .offset(x: 9, y: -6)
                            }
                        }
                        Text(tab.shortTitle)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(selected == tab ? Theme.textPrimary : Theme.textMuted)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(selected == tab ? Theme.accent.opacity(0.18) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(selected == tab ? Theme.accent.opacity(0.5) : Color.clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selected == tab ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Theme.surface.opacity(0.97))
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Theme.border, lineWidth: 1))
                .shadow(color: Color.black.opacity(0.45), radius: 18, y: 8)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }
}
