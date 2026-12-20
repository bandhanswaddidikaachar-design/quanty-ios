import SwiftUI

struct SignInSheet: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var connector: MobileConnectorService
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                QuantyBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        QuantyWordmark(markSize: 54)
                            .padding(.top, 8)

                        Text("Sign in with QuantID")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.textPrimary)

                        Text("QuantID uses OAuth 2.0 Authorization Code with PKCE (S256). Your browser opens id.quantmail.in and returns to quanty://auth/callback. Tokens are stored only in the iOS Keychain.")
                            .font(.system(size: 14, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if appState.isSignedIn {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 10) {
                                    Image(systemName: "checkmark.seal.fill")
                                        .foregroundStyle(Theme.success)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Signed in")
                                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                                            .foregroundStyle(Theme.textPrimary)
                                        Text(appState.accountName.isEmpty ? "Quantrinity account" : appState.accountName)
                                            .font(.system(size: 13, design: .rounded))
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                    Spacer()
                                }
                                .quantyCard()

                                Button {
                                    appState.signOut(connector: connector)
                                    dismiss()
                                } label: {
                                    Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(QuantySecondaryButtonStyle())
                            }
                        } else {
                            Button {
                                Task { await appState.signIn() }
                            } label: {
                                HStack(spacing: 8) {
                                    if appState.isSigningIn {
                                        ProgressView()
                                            .tint(.white)
                                    } else {
                                        Image(systemName: "person.badge.key.fill")
                                    }
                                    Text(appState.isSigningIn ? "Waiting for QuantID…" : "Sign in with QuantID")
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(QuantyPrimaryButtonStyle())
                            .disabled(appState.isSigningIn)
                        }

                        if let error = appState.authError {
                            QuantyBanner(text: error, color: Theme.danger)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Configuration")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.textMuted)
                                .textCase(.uppercase)
                            Text("Issuer: \(AppConfig.oidcIssuerString)")
                            Text("Client ID: \(AppConfig.oidcClientID)")
                            Text("Redirect: \(AppConfig.oidcRedirectURI)")
                        }
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.textMuted)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Theme.border, lineWidth: 1)
                        )
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Quanty Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Theme.accent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
