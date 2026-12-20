import SwiftUI

struct PairingSheet: View {
    let payload: PairingPayload
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var connector: MobileConnectorService
    @Environment(\.dismiss) private var dismiss

    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var showScanner = false

    var body: some View {
        NavigationStack {
            ZStack {
                QuantyBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        QuantyWordmark(markSize: 46)
                            .padding(.top, 6)

                        Text("Pair this iPhone")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.textPrimary)

                        Text("Quanty Mobile Connector lets your agent request approved native iOS actions: calendar, reminders, health, contacts, location and timers.")
                            .font(.system(size: 13, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("PAIRING CODE")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.textMuted)
                                .kerning(0.6)
                            Text(payload.code)
                                .font(.system(size: 18, weight: .bold, design: .monospaced))
                                .foregroundStyle(Theme.textPrimary)
                                .textSelection(.enabled)
                            if let deviceId = payload.deviceId {
                                Text("Device ID: \(deviceId)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                        .quantyCard()

                        if payload.token != nil {
                            QuantyBanner(
                                text: "This QR embeds device credentials. They are stored only in the iOS Keychain.",
                                color: Theme.accentCyan
                            )
                        }

                        Button {
                            Task { await pair(with: payload) }
                        } label: {
                            HStack(spacing: 8) {
                                if isSubmitting {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "link.badge.plus")
                                }
                                Text(isSubmitting ? "Pairing…" : "Pair this iPhone")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(QuantyPrimaryButtonStyle())
                        .disabled(isSubmitting)

                        Button {
                            showScanner = true
                        } label: {
                            Label("Scan a different QR code", systemImage: "qrcode.viewfinder")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(QuantySecondaryButtonStyle())

                        if let errorMessage {
                            QuantyBanner(text: errorMessage, color: Theme.danger)
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Quanty Pairing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .sheet(isPresented: $showScanner) {
                QRScannerSheet { raw in
                    showScanner = false
                    guard let parsed = PairingPayload.parse(raw: raw) else {
                        errorMessage = "That QR code is not a Quanty pairing code."
                        return
                    }
                    Task { await pair(with: parsed) }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func pair(with target: PairingPayload) async {
        guard !isSubmitting else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            let credentials = try await connector.claimPairing(payload: target)
            appState.toast = "Paired as \(credentials.deviceName)"
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
