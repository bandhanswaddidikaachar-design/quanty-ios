import Foundation
import AuthenticationServices
import UIKit
import Combine

/// Handles QuantID OIDC Authorization Code + PKCE (S256) via
/// `ASWebAuthenticationSession`, discovery, token exchange and refresh.
@MainActor
final class OIDCClient: NSObject, ObservableObject {
    @Published private(set) var isAuthenticating = false
    @Published private(set) var lastError: String?

    private var discovery: OIDCDiscovery?
    private var authSession: ASWebAuthenticationSession?
    private var presenter: WebAuthPresenter?

    func discover(forceRefresh: Bool = false) async throws -> OIDCDiscovery {
        if !forceRefresh, let discovery { return discovery }
        var lastMessage = "Unknown error"
        for rawURL in AppConfig.oidcDiscoveryURLStrings {
            guard let url = URL(string: rawURL) else { continue }
            do {
                var request = URLRequest(url: url)
                request.httpMethod = "GET"
                request.timeoutInterval = 15
                request.setValue("application/json", forHTTPHeaderField: "Accept")
                request.setValue(AppConfig.userAgent, forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    lastMessage = "No HTTP response"
                    continue
                }
                guard (200..<300).contains(http.statusCode) else {
                    lastMessage = "HTTP \(http.statusCode) from \(url.host ?? "issuer")"
                    continue
                }
                let decoded = try JSONDecoder().decode(OIDCDiscovery.self, from: data)
                guard !decoded.authorizationEndpoint.isEmpty, !decoded.tokenEndpoint.isEmpty else {
                    lastMessage = "Discovery document is missing endpoints"
                    continue
                }
                discovery = decoded
                return decoded
            } catch {
                lastMessage = error.localizedDescription
            }
        }
        throw OIDCError.discoveryFailed(lastMessage)
    }

    /// Runs the full interactive PKCE sign-in and returns the stored session.
    func signIn() async throws -> StoredAuthSession {
        isAuthenticating = true
        lastError = nil
        defer { isAuthenticating = false }

        let config = try await discover()
        let pkce = PKCE.generatePair()
        let state = PKCE.randomURLSafeString(byteCount: 24)
        let nonce = PKCE.randomURLSafeString(byteCount: 24)

        var components = URLComponents(string: config.authorizationEndpoint)
        components?.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: AppConfig.oidcClientID),
            URLQueryItem(name: "redirect_uri", value: AppConfig.oidcRedirectURI),
            URLQueryItem(name: "scope", value: AppConfig.oidcScopes.joined(separator: " ")),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "nonce", value: nonce),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: pkce.method)
        ]
        guard let authorizationURL = components?.url else {
            throw OIDCError.invalidAuthorizationURL
        }

        let callbackURL = try await startWebAuthentication(url: authorizationURL)
        guard case .authCallback(let code, let returnedState, let error, let errorDescription)? = QuantyDeepLink.parse(callbackURL) else {
            throw OIDCError.missingCode
        }
        if let error {
            throw OIDCError.tokenExchangeFailed(errorDescription ?? error)
        }
        guard let returnedState, returnedState == state else {
            throw OIDCError.stateMismatch
        }
        guard !code.isEmpty else {
            throw OIDCError.missingCode
        }

        let tokens = try await exchangeCode(code: code, verifier: pkce.verifier, config: config)

        if let idToken = tokens.idToken {
            let claims = JWTClaims.decodePayload(idToken)
            if let nonceClaim = claims["nonce"] as? String, nonceClaim != nonce {
                throw OIDCError.nonceMismatch
            }
        }

        let claims = tokens.idToken.map { JWTClaims.decodePayload($0) } ?? [:]
        let session = StoredAuthSession(
            accessToken: tokens.accessToken,
            refreshToken: tokens.refreshToken,
            idToken: tokens.idToken,
            expiresAt: tokens.expiresIn.map { Date().addingTimeInterval($0) },
            scope: tokens.scope,
            subject: claims["sub"] as? String,
            email: claims["email"] as? String,
            name: (claims["name"] as? String) ?? (claims["preferred_username"] as? String),
            clientID: AppConfig.oidcClientID,
            issuer: config.issuer,
            tokenType: tokens.tokenType
        )
        return session
    }

    func refresh(refreshToken: String) async throws -> OIDCTokenResponse {
        let config = try await discover()
        guard let url = URL(string: config.tokenEndpoint) else {
            throw OIDCError.tokenExchangeFailed("Invalid token endpoint")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(AppConfig.userAgent, forHTTPHeaderField: "User-Agent")
        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "grant_type", value: "refresh_token"),
            URLQueryItem(name: "refresh_token", value: refreshToken),
            URLQueryItem(name: "client_id", value: AppConfig.oidcClientID)
        ]
        request.httpBody = Data((form.percentEncodedQuery ?? "").utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw OIDCError.tokenExchangeFailed(Self.serverError(data: data, fallback: "HTTP \(status)"))
        }
        return try JSONDecoder().decode(OIDCTokenResponse.self, from: data)
    }

    private func exchangeCode(code: String, verifier: String, config: OIDCDiscovery) async throws -> OIDCTokenResponse {
        guard let url = URL(string: config.tokenEndpoint) else {
            throw OIDCError.tokenExchangeFailed("Invalid token endpoint")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(AppConfig.userAgent, forHTTPHeaderField: "User-Agent")

        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "redirect_uri", value: AppConfig.oidcRedirectURI),
            URLQueryItem(name: "client_id", value: AppConfig.oidcClientID),
            URLQueryItem(name: "code_verifier", value: verifier)
        ]
        request.httpBody = Data((form.percentEncodedQuery ?? "").utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OIDCError.tokenExchangeFailed("No HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw OIDCError.tokenExchangeFailed(Self.serverError(data: data, fallback: "HTTP \(http.statusCode)"))
        }
        do {
            return try JSONDecoder().decode(OIDCTokenResponse.self, from: data)
        } catch {
            throw OIDCError.tokenExchangeFailed("Unexpected token response")
        }
    }

    private func startWebAuthentication(url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            let session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: AppConfig.oidcCallbackScheme
            ) { callbackURL, error in
                if let error {
                    let nsError = error as NSError
                    if nsError.domain == ASWebAuthenticationSessionError.errorDomain,
                       nsError.code == ASWebAuthenticationSessionError.Code.canceledLogin.rawValue {
                        continuation.resume(throwing: OIDCError.userCancelled)
                    } else {
                        continuation.resume(throwing: OIDCError.tokenExchangeFailed(error.localizedDescription))
                    }
                    return
                }
                guard let callbackURL else {
                    continuation.resume(throwing: OIDCError.missingCode)
                    return
                }
                continuation.resume(returning: callbackURL)
            }

            let presenter = WebAuthPresenter(anchor: Self.activeWindow())
            self.presenter = presenter
            session.presentationContextProvider = presenter
            session.prefersEphemeralWebBrowserSession = false
            self.authSession = session

            if !session.start() {
                continuation.resume(throwing: OIDCError.tokenExchangeFailed("Unable to start authentication session"))
            }
        }
    }

    private static func activeWindow() -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let window = scene.windows.first(where: { $0.isKeyWindow }) { return window }
            if let window = scene.windows.first { return window }
        }
        return ASPresentationAnchor()
    }

    private static func serverError(data: Data, fallback: String) -> String {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let description = object["error_description"] as? String, !description.isEmpty { return description }
            if let code = object["error"] as? String, !code.isEmpty { return code }
        }
        return fallback
    }
}

private final class WebAuthPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    let anchor: ASPresentationAnchor

    init(anchor: ASPresentationAnchor) {
        self.anchor = anchor
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        anchor
    }
}
