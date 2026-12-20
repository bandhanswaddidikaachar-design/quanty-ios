import Foundation
import SwiftUI

enum AppTab: String, CaseIterable, Identifiable {
    case chat
    case feed
    case brain
    case decisions
    case apps

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chat: return "Chat"
        case .feed: return "Feed"
        case .brain: return "Brain"
        case .decisions: return "Decisions"
        case .apps: return "Apps & Code"
        }
    }

    var shortTitle: String {
        switch self {
        case .chat: return "Chat"
        case .feed: return "Feed"
        case .brain: return "Brain"
        case .decisions: return "Decisions"
        case .apps: return "Apps"
        }
    }

    var systemImage: String {
        switch self {
        case .chat: return "bubble.left.and.bubble.right.fill"
        case .feed: return "sun.max.fill"
        case .brain: return "brain.head.profile"
        case .decisions: return "checkmark.seal.fill"
        case .apps: return "square.grid.2x2.fill"
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: AppTab = .chat
    @Published var isSignedIn: Bool = false
    @Published var accountName: String = ""
    @Published var authError: String?
    @Published var isSigningIn: Bool = false
    @Published var hostStatus: HostStatus?
    @Published var isProbingHost: Bool = false
    @Published var toast: String?
    @Published var approvalBadge: Int = 0
    @Published var webResetToken: Int = 0
    @Published var pendingPairing: PairingPayload?
    @Published var showSignInSheet: Bool = false
    @Published var showVoiceSheet: Bool = false

    /// Web app URL loaded in the Chat tab (and re-used for sign-in redirects).
    var chatURL: URL { AppConfig.webAppURL }

    let oidc = OIDCClient()
    private let api = QuantyAPI.shared

    init() {
        refreshAuthState()
    }

    func refreshAuthState() {
        AuthStore.shared.reload()
        let hasSession = AuthStore.shared.hasStoredSession
        let hasCookieOrToken = api.hasDashboardCredentials
        isSignedIn = hasSession || hasCookieOrToken
        if let session = AuthStore.shared.session {
            accountName = session.displayName
        } else if hasCookieOrToken {
            accountName = "Quanty dashboard session"
        } else {
            accountName = ""
        }
        if !isSignedIn { approvalBadge = 0 }
    }

    func bootstrap(connector: MobileConnectorService) async {
        refreshAuthState()
        connector.refreshPairingState()
        if connector.isPaired {
            connector.startPolling()
        }
        await refreshHostStatus()
        if isSignedIn {
            await refreshBadge()
        }
    }

    func refreshHostStatus() async {
        isProbingHost = true
        hostStatus = await api.probeHostStatus()
        isProbingHost = false
    }

    func signIn() async {
        guard !isSigningIn else { return }
        isSigningIn = true
        authError = nil
        defer { isSigningIn = false }
        do {
            let session = try await oidc.signIn()
            try AuthStore.shared.save(session)
            refreshAuthState()
            await refreshBadge()
            showSignInSheet = false
            toast = "Signed in as \(session.displayName)"
        } catch {
            authError = error.localizedDescription
        }
    }

    func signOut(connector: MobileConnectorService) {
        AuthStore.shared.clear()
        clearDashboardCookies()
        refreshAuthState()
        connector.unpair()
        webResetToken += 1
        toast = "Signed out"
    }

    private func clearDashboardCookies() {
        let storage = HTTPCookieStorage.shared
        let host = AppConfig.apiBaseURL.host?.lowercased() ?? "quanty.quantrinity.in"
        for cookie in storage.cookies ?? [] {
            let domain = cookie.domain.lowercased()
            if domain.contains(host) || host.contains(domain.replacingOccurrences(of: ".", with: "")) {
                storage.deleteCookie(cookie)
            }
        }
    }

    func refreshBadge() async {
        guard isSignedIn else {
            approvalBadge = 0
            return
        }
        do {
            let cards = try await api.fetchApprovals()
            approvalBadge = cards.count
        } catch {
            // The Decisions tab surfaces the concrete error state.
        }
    }

    func handleIncomingURL(_ url: URL, connector: MobileConnectorService) async {
        guard let deepLink = QuantyDeepLink.parse(url) else { return }
        switch deepLink {
        case .authCallback:
            if oidc.isAuthenticating {
                // ASWebAuthenticationSession completes the exchange itself.
                return
            }
            authError = "Sign-in callback received outside an active session. Tap Sign in to try again."
            showSignInSheet = true
        case .pair(let code, let deviceId, let token, let baseURL):
            pendingPairing = PairingPayload(code: code, deviceId: deviceId, token: token, baseURL: baseURL)
            selectedTab = .apps
        case .open(let path):
            navigate(to: path)
        }
    }

    func navigate(to path: String) {
        let lowered = path.lowercased()
        if lowered.contains("brain") { selectedTab = .brain }
        else if lowered.contains("feed") { selectedTab = .feed }
        else if lowered.contains("decision") || lowered.contains("approval") { selectedTab = .decisions }
        else if lowered.contains("app") || lowered.contains("code") || lowered.contains("pair") || lowered.contains("device") { selectedTab = .apps }
        else { selectedTab = .chat }
    }

    func completePairing(payload: PairingPayload, connector: MobileConnectorService) async {
        do {
            let creds = try await connector.claimPairing(payload: payload)
            pendingPairing = nil
            toast = "Paired as \(creds.deviceName)"
        } catch {
            connector.refreshPairingState()
            pendingPairing = nil
            toast = error.localizedDescription
        }
    }
}
