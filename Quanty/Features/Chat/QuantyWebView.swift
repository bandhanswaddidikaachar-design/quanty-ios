import SwiftUI
import UIKit
import WebKit

/// Native WKWebView wrapper for the Quanty web app. Mirrors the website's
/// cookies into `HTTPCookieStorage` so native API calls reuse the dashboard
/// session established in the web view.
struct QuantyWebView: UIViewRepresentable {
    let url: URL
    let resetToken: Int
    let reloadToken: Int
    @Binding var isLoading: Bool
    @Binding var progress: Double
    @Binding var errorMessage: String?
    var onSessionCookiesChanged: () -> Void = {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.keyboardDismissMode = .interactive
        webView.isOpaque = false
        let background = UIColor(red: 0x07 / 255.0, green: 0x08 / 255.0, blue: 0x12 / 255.0, alpha: 1)
        webView.backgroundColor = background
        webView.scrollView.backgroundColor = background

        let refreshControl = UIRefreshControl()
        refreshControl.tintColor = UIColor(red: 0.486, green: 0.424, blue: 1.0, alpha: 1)
        refreshControl.addTarget(context.coordinator, action: #selector(Coordinator.handleRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl

        context.coordinator.webView = webView
        context.coordinator.refreshControl = refreshControl
        context.coordinator.lastResetToken = resetToken
        context.coordinator.lastReloadToken = reloadToken
        context.coordinator.observe(webView: webView)

        let cookieObserver = CookieStoreObserver { [weak coordinator = context.coordinator] in
            coordinator?.syncCookies()
        }
        context.coordinator.cookieObserver = cookieObserver
        configuration.websiteDataStore.httpCookieStore.add(cookieObserver)

        context.coordinator.load(url: url)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.parent = self

        if context.coordinator.lastResetToken != resetToken {
            context.coordinator.lastResetToken = resetToken
            context.coordinator.clearWebDataAndReload(url: url)
            return
        }
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            context.coordinator.reload(url: url)
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.tearDown()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: QuantyWebView
        weak var webView: WKWebView?
        weak var refreshControl: UIRefreshControl?
        var cookieObserver: CookieStoreObserver?
        var lastResetToken = 0
        var lastReloadToken = 0
        private var lastLoadedURL: URL?
        private var progressObservation: NSKeyValueObservation?

        init(_ parent: QuantyWebView) {
            self.parent = parent
        }

        func observe(webView: WKWebView) {
            progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
                let value = view.estimatedProgress
                DispatchQueue.main.async {
                    self?.parent.progress = value
                }
            }
        }

        func load(url: URL) {
            lastLoadedURL = url
            DispatchQueue.main.async { [weak self] in
                self?.parent.isLoading = true
                self?.parent.errorMessage = nil
            }
            webView?.load(URLRequest(url: url, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 30))
        }

        func reload(url: URL) {
            if let webView, webView.url != nil {
                webView.reload()
            } else {
                load(url: url)
            }
        }

        @objc func handleRefresh(_ sender: UIRefreshControl) {
            if let webView, webView.url != nil {
                webView.reload()
            } else if let lastLoadedURL {
                webView?.load(URLRequest(url: lastLoadedURL))
            } else {
                sender.endRefreshing()
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.isLoading = true
            parent.errorMessage = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.isLoading = false
            parent.progress = 1.0
            refreshControl?.endRefreshing()
            syncCookies()
            parent.onSessionCookiesChanged()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleFailure(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleFailure(error)
        }

        private func handleFailure(_ error: Error) {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
            parent.isLoading = false
            refreshControl?.endRefreshing()
            parent.errorMessage = error.localizedDescription
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "quanty" {
                decisionHandler(.cancel)
                DispatchQueue.main.async { UIApplication.shared.open(url) }
                return
            }
            if scheme != "http" && scheme != "https" && scheme != "about" {
                decisionHandler(.cancel)
                DispatchQueue.main.async { UIApplication.shared.open(url) }
                return
            }
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }

        func syncCookies() {
            guard let webView else { return }
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                for cookie in cookies {
                    HTTPCookieStorage.shared.setCookie(cookie)
                }
            }
        }

        func clearWebDataAndReload(url: URL) {
            let store = webView?.configuration.websiteDataStore ?? WKWebsiteDataStore.default()
            let types = WKWebsiteDataStore.allWebsiteDataTypes()
            store.removeData(ofTypes: types, modifiedSince: .distantPast) { [weak self] in
                DispatchQueue.main.async {
                    HTTPCookieStorage.shared.removeCookies(since: .distantPast)
                    self?.webView?.load(URLRequest(url: url))
                }
            }
        }

        func tearDown() {
            progressObservation?.invalidate()
            progressObservation = nil
            if let cookieObserver {
                webView?.configuration.websiteDataStore.httpCookieStore.remove(cookieObserver)
            }
            cookieObserver = nil
        }
    }
}

final class CookieStoreObserver: NSObject, WKHTTPCookieStoreObserver {
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        DispatchQueue.main.async { [onChange] in
            onChange()
        }
    }
}
