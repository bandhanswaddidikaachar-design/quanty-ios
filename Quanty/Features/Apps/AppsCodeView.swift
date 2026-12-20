import Combine
import SwiftUI

@MainActor
final class AppsViewModel: ObservableObject {
    @Published var connections: [EcosystemConnection] = []
    @Published var isLoading = false
    @Published var hasLoaded = false
    @Published var errorMessage: String?

    func load(isSignedIn: Bool) async {
        guard isSignedIn else {
            connections = []
            errorMessage = nil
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
            connections = try await QuantyAPI.shared.fetchConnections()
            errorMessage = nil
        } catch {
            connections = []
            errorMessage = error.localizedDescription
        }
    }
}

struct AppsCodeView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var connector: MobileConnectorService
    @Environment(\.openURL) private var openURL
    @StateObject private var viewModel = AppsViewModel()

    @State private var pairingCode: PairingCodeInfo?
    @State private var pairingError: String?
    @State private var isCreatingCode = false
    @State private var showScanner = false
    @State private var manualPairInput = ""
    @State private var isClaimingManual = false
    @State private var pendingLocalPayload: PairingPayload?

    var body: some View {
        NavigationStack {
            ZStack {
                QuantyBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        quantCodeSection
                        appsSection
                        pairingSection
                        capabilitiesSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .refreshable {
                    await viewModel.load(isSignedIn: appState.isSignedIn)
                    if appState.isSignedIn {
                        await appState.refreshHostStatus()
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task(id: appState.isSignedIn) {
            await viewModel.load(isSignedIn: appState.isSignedIn)
        }
        .sheet(isPresented: $showScanner) {
            QRScannerSheet { raw in
                showScanner = false
                guard let parsed = PairingPayload.parse(raw: raw) else {
                    pairingError = "That QR code is not a Quanty pairing code."
                    return
                }
                Task { await claim(payload: parsed) }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Apps & Code")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text("QuantCode, Quantrinity app health and your paired iPhone connector.")
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            QuantyIconButton(systemName: "arrow.clockwise") {
                Task {
                    await viewModel.load(isSignedIn: appState.isSignedIn)
                    await appState.refreshHostStatus()
                }
            }
        }
    }

    // MARK: QuantCode

    private var quantCodeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuantySectionTitle(title: "QuantCode", subtitle: "Your coding agent workspace on quanty.quantrinity.in.")
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.accentCyan)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Open QuantCode workspace")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.textPrimary)
                        Text(AppConfig.apiBaseURLString)
                            .font(.system(size: 12, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                }
                HStack(spacing: 8) {
                    Button {
                        appState.selectedTab = .chat
                    } label: {
                        Label("Open in Chat", systemImage: "bubble.left.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(QuantySecondaryButtonStyle())

                    Button {
                        openURL(AppConfig.webAppURL)
                    } label: {
                        Label("Open in Safari", systemImage: "safari.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(QuantyPrimaryButtonStyle())
                }
            }
            .quantyCard()
        }
    }

    // MARK: Quantrinity apps

    private var appsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuantySectionTitle(
                title: "Quantrinity apps",
                subtitle: "Live health from GET /api/plugins/quantos-ecosystem/connections."
            )
            if !appState.isSignedIn {
                QuantyEmptyState(
                    icon: "square.grid.2x2.fill",
                    title: "Sign in to check app health",
                    message: "Connect your Quantrinity account to see live QuantMail, QuantGit, QuantCooks and QuantZing status.",
                    actionTitle: "Sign in with QuantID"
                ) {
                    appState.showSignInSheet = true
                }
            } else if viewModel.isLoading && !viewModel.hasLoaded {
                ProgressView("Checking Quantrinity apps…")
                    .tint(Theme.accent)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else if let error = viewModel.errorMessage {
                VStack(alignment: .leading, spacing: 10) {
                    QuantyBanner(text: error)
                    Button("Retry") {
                        Task { await viewModel.load(isSignedIn: true) }
                    }
                    .buttonStyle(QuantySecondaryButtonStyle())
                }
            } else if viewModel.connections.isEmpty {
                QuantyEmptyState(
                    icon: "square.grid.2x2",
                    title: "No connections returned",
                    message: "The Quantrinity ecosystem connections endpoint returned an empty list."
                )
            } else {
                VStack(spacing: 8) {
                    ForEach(viewModel.connections) { connection in
                        connectionRow(connection)
                    }
                }
            }
        }
    }

    private func connectionRow(_ connection: EcosystemConnection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon(for: connection.id))
                    .foregroundStyle(connection.isHealthy ? Theme.success : Theme.warning)
                    .frame(width: 22)
                Text(connection.name)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 4)
                StatusPill(
                    text: connection.displayStatus,
                    color: connection.isHealthy ? Theme.success : (connection.isDisconnected ? Theme.danger : Theme.warning)
                )
            }
            if let detail = connection.detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            if !connection.scopes.isEmpty {
                Text(connection.scopes.joined(separator: " · "))
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.textMuted)
            }
            if let rawURL = connection.url, let url = URL(string: rawURL) {
                Link(destination: url) {
                    HStack(spacing: 4) {
                        Text("Open \(connection.name)")
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.accentCyan)
                }
            }
        }
        .quantyCard()
    }

    private func icon(for id: String) -> String {
        if id.contains("mail") { return "envelope.fill" }
        if id.contains("git") || id.contains("code") { return "chevron.left.forwardslash.chevron.right" }
        if id.contains("cook") { return "fork.knife" }
        if id.contains("zing") { return "play.rectangle.fill" }
        return "app.fill"
    }

    // MARK: Pairing & device

    private var pairingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuantySectionTitle(
                title: "Paired device",
                subtitle: "Quanty Mobile Connector runs approved native iOS commands for your agent."
            )
            VStack(alignment: .leading, spacing: 12) {
                if connector.isPaired, let credentials = connector.credentials {
                    HStack(spacing: 10) {
                        Image(systemName: "iphone.gen3.badge.checkmark")
                            .foregroundStyle(Theme.success)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(credentials.deviceName)
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.textPrimary)
                            Text("Device ID: \(credentials.deviceID)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        StatusPill(text: "Paired", color: Theme.success)
                    }

                    HStack(spacing: 12) {
                        Label("Last poll: \(Formatters.relative(connector.lastPollAt))", systemImage: "arrow.triangle.2.circlepath")
                        Label("\(connector.processedCount) handled", systemImage: "checklist")
                    }
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.textMuted)

                    if connector.isPolling {
                        Label("Polling for requests…", systemImage: "dot.radiowaves.left.and.right")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.accentCyan)
                    }

                    if let error = connector.lastError {
                        QuantyBanner(text: error, color: Theme.danger)
                    }

                    if !connector.recentActivity.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("RECENT COMMANDS")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.textMuted)
                                .kerning(0.6)
                            ForEach(connector.recentActivity.prefix(6)) { activity in
                                HStack(spacing: 8) {
                                    Image(systemName: activity.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(activity.ok ? Theme.success : Theme.danger)
                                    Text(activity.command)
                                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(activity.detail)
                                        .font(.system(size: 11, design: .rounded))
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }

                    Button {
                        connector.unpair()
                        pairingCode = nil
                        appState.toast = "Device unpaired"
                    } label: {
                        Label("Unpair this iPhone", systemImage: "link.badge.minus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(QuantySecondaryButtonStyle())
                } else {
                    Text("This iPhone is not paired. Create a pairing code here, then scan it from the Quanty desktop Connections screen, or scan a QR shown by Quanty.")
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if appState.isSignedIn {
                        Button {
                            Task { await createCode() }
                        } label: {
                            HStack(spacing: 8) {
                                if isCreatingCode {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "qrcode")
                                }
                                Text(isCreatingCode ? "Creating pairing code…" : "Create pairing code")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(QuantyPrimaryButtonStyle())
                        .disabled(isCreatingCode)
                    } else {
                        Button {
                            appState.showSignInSheet = true
                        } label: {
                            Label("Sign in with QuantID", systemImage: "person.badge.key.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(QuantyPrimaryButtonStyle())
                    }

                    if let pairingCode {
                        VStack(spacing: 12) {
                            QRCodeView(text: "quanty://pair?code=\(pairingCode.code)")
                                .frame(width: 220, height: 220)
                            Text(pairingCode.code)
                                .font(.system(size: 18, weight: .bold, design: .monospaced))
                                .foregroundStyle(Theme.textPrimary)
                                .textSelection(.enabled)
                            if let expires = pairingCode.expiresAt {
                                Text("Expires \(Formatters.friendlyDate(expires))")
                                    .font(.system(size: 11, design: .rounded))
                                    .foregroundStyle(Theme.textMuted)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }

                    Button {
                        showScanner = true
                    } label: {
                        Label("Scan pairing QR code", systemImage: "qrcode.viewfinder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(QuantySecondaryButtonStyle())

                    HStack(spacing: 8) {
                        TextField("quanty://pair?code=… or code", text: $manualPairInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Theme.textPrimary)
                            .padding(10)
                            .background(Theme.surfaceHigh)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Theme.border, lineWidth: 1)
                            )
                        Button {
                            guard let parsed = PairingPayload.parse(raw: manualPairInput) else {
                                pairingError = "Enter a quanty://pair?code=... link or pairing code."
                                return
                            }
                            pendingLocalPayload = parsed
                        } label: {
                            Text("Pair")
                        }
                        .buttonStyle(QuantyPrimaryButtonStyle())
                        .disabled(manualPairInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if let pairingError {
                        QuantyBanner(text: pairingError, color: Theme.danger)
                    }
                }
            }
            .quantyCard()
        }
        .sheet(item: $pendingLocalPayload) { payload in
            PairingSheet(payload: payload)
                .environmentObject(appState)
                .environmentObject(connector)
        }
    }

    private func createCode() async {
        guard !isCreatingCode else { return }
        isCreatingCode = true
        pairingError = nil
        defer { isCreatingCode = false }
        do {
            pairingCode = try await connector.createPairingCode()
        } catch {
            pairingError = error.localizedDescription
        }
    }

    private func claim(payload: PairingPayload) async {
        pairingError = nil
        do {
            let credentials = try await connector.claimPairing(payload: payload)
            appState.toast = "Paired as \(credentials.deviceName)"
        } catch {
            pairingError = error.localizedDescription
        }
    }

    // MARK: Native capabilities

    private var capabilitiesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuantySectionTitle(
                title: "Native iOS capabilities",
                subtitle: "Permissions are requested only when a feature or approved command needs them."
            )
            VStack(alignment: .leading, spacing: 8) {
                capabilityRow("calendar", "Calendar (EventKit)")
                capabilityRow("checklist", "Reminders (EventKit)")
                capabilityRow("heart.fill", "Health summary & logging (HealthKit)")
                capabilityRow("person.crop.circle", "Contacts lookup")
                capabilityRow("location.fill", "Current location (when in use)")
                capabilityRow("timer", "Timers & alarms (\(NotificationService.shared.schedulerName))")
                capabilityRow("waveform", "Voice input (Speech + AVAudioEngine)")
            }
            .quantyCard()
        }
    }

    private func capabilityRow(_ icon: String, _ title: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.accentCyan)
                .frame(width: 22)
            Text(title)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
        }
    }
}
