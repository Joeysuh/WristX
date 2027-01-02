import Combine
import SwiftUI
import UIKit
import WebKit

@MainActor
final class PopupWebSession: Identifiable, ObservableObject {
    let id = UUID()
    let webView: WKWebView
    @Published fileprivate(set) var currentURL: URL?
    @Published fileprivate(set) var canGoBack = false
    @Published fileprivate(set) var isLoading = false

    fileprivate var coordinator: LiveWebPopupCoordinator?

    var hostLabel: String {
        guard let url = currentURL, let host = url.host, !host.isEmpty else {
            return "Sign In"
        }
        return host.lowercased().hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    init(webView: WKWebView, initialURL: URL?) {
        self.webView = webView
        self.currentURL = (initialURL?.absoluteString == "about:blank") ? nil : initialURL
    }

    func goBack() {
        if webView.canGoBack { webView.goBack() }
    }

    fileprivate func syncMetrics() {
        canGoBack = webView.canGoBack
        isLoading = webView.isLoading
        if let url = webView.url, url.absoluteString != "about:blank" {
            currentURL = url
        }
    }

    fileprivate func tearDown() {
        coordinator?.unbind(webView: webView)
        coordinator = nil
    }
}

@MainActor
final class LiveWebController: ObservableObject {
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var isLoading = false
    @Published private(set) var estimatedProgress: Double = 0
    @Published private(set) var currentURL: URL?
    @Published private(set) var pageTitle: String = ""
    @Published private(set) var isSignedIn = false
    @Published private(set) var detectedHandle: String = ""
    @Published private(set) var capturedPostCount: Int = 0
    @Published private(set) var lastError: String?
    @Published private(set) var activePopup: PopupWebSession?

    var onFeedCaptured: (([SocialPost], URL?) -> Void)?
    var onIdentityDetected: ((Bool, String, String) -> Void)?

    fileprivate weak var webView: WKWebView?
    private(set) var activeAccountID: UUID?
    private var activeSessionKey: String?
    private var pendingURL: URL?
    private var pendingSessionKey: String?

    nonisolated static func sessionKey(accountID: UUID, isEphemeral: Bool, nonce: Int) -> String {
        "\(accountID.uuidString)-\(isEphemeral)-\(nonce)"
    }

    nonisolated static func hasSignedInCookie(in cookies: [HTTPCookie]) -> Bool {
        let now = Date()
        let isReddit = !AppBrand.isMicroblog
        let targetNames: Set<String> = isReddit ? ["reddit_session", "token_v2", "session_tracker"] : ["auth_token"]
        let allowedDomains: [String] = isReddit ? ["reddit.com"] : ["x.com", "twitter.com"]

        return cookies.contains { cookie in
            guard targetNames.contains(cookie.name) else { return false }
            guard !cookie.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
            if let expires = cookie.expiresDate, expires <= now { return false }
            let domain = cookie.domain.lowercased()
            return allowedDomains.contains { domain == $0 || domain.hasSuffix(".\($0)") }
        }
    }

    static func checkPersistedSignIn(for accountID: UUID) async -> Bool {
        // Avoid calling WKWebsiteDataStore(forIdentifier:) unless the store already exists on disk.
        let existing = await AppStore.existingWebDataStoreIDs()
        guard existing.contains(accountID) else { return false }
        let dataStore = WKWebsiteDataStore(forIdentifier: accountID)
        let cookies = await dataStore.httpCookieStore.allCookies()
        return hasSignedInCookie(in: cookies)
    }

    func navigate(to url: URL, sessionKey: String? = nil) {
        dismissPopup()
        if let webView,
           let activeSessionKey,
           sessionKey == nil || activeSessionKey == sessionKey {
            pendingURL = nil
            pendingSessionKey = nil
            lastError = nil
            pageTitle = ""
            currentURL = url
            webView.load(URLRequest(url: url))
        } else {
            pendingURL = url
            pendingSessionKey = sessionKey
        }
    }

    func load(_ url: URL) {
        navigate(to: url, sessionKey: nil)
    }

    func goBack() {
        guard let webView, webView.canGoBack else { return }
        lastError = nil
        webView.goBack()
    }

    func goForward() {
        guard let webView, webView.canGoForward else { return }
        lastError = nil
        webView.goForward()
    }

    func reload() {
        guard let webView else { return }
        lastError = nil
        if webView.url == nil, let fallback = currentURL {
            webView.load(URLRequest(url: fallback))
        } else {
            webView.reload()
        }
    }

    func checkAuthCookies() {
        guard let webView else { return }
        let targetWebView = webView
        targetWebView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self, weak targetWebView] cookies in
            let signedIn = Self.hasSignedInCookie(in: cookies)
            DispatchQueue.main.async {
                guard let self, let targetWebView, self.webView === targetWebView else { return }
                if self.isSignedIn != signedIn {
                    self.isSignedIn = signedIn
                }
            }
        }
    }

    func purgeActiveWebData() async {
        dismissPopup()
        guard let webView else { return }
        let dataStore = webView.configuration.websiteDataStore
        await dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    func dismissPopup(_ matching: WKWebView? = nil) {
        guard let popup = activePopup else { return }
        if let matching, popup.webView !== matching { return }
        popup.tearDown()
        activePopup = nil
        checkAuthCookies()
    }

    func triggerImmediateExtract() {
        guard let webView else { return }
        webView.evaluateJavaScript("window.__wristExtractFeed ? window.__wristExtractFeed() : null") { [weak self] value, _ in
            guard let dict = value as? [String: Any] else { return }
            Task { @MainActor [weak self] in
                self?.handleBridgePayload(dict)
            }
        }
    }

    func switchXHomeTab(_ tab: String) {
        guard AppBrand.isMicroblog, let webView else { return }
        let safe = tab == "following" ? "following" : "foryou"
        webView.evaluateJavaScript("window.__wristSwitchXTab && window.__wristSwitchXTab('\(safe)')") { [weak self] _, _ in
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_100_000_000)
                self?.triggerImmediateExtract()
            }
        }
    }

    fileprivate func handleBridgePayload(_ dict: [String: Any]) {
        if let ident = dict["identity"] as? [String: Any] {
            let domSignedIn = ident["signedIn"] as? Bool ?? false
            let handle = (ident["handle"] as? String)?.trimmed ?? ""
            let displayName = (ident["displayName"] as? String)?.trimmed ?? ""
            let effectiveSignedIn = domSignedIn || isSignedIn
            if domSignedIn && !isSignedIn { isSignedIn = true }
            if !handle.isEmpty && detectedHandle != handle { detectedHandle = handle }
            if effectiveSignedIn || !handle.isEmpty {
                onIdentityDetected?(effectiveSignedIn, handle, displayName)
            }
        }
        if let rawPosts = dict["posts"] as? [[String: Any]], !rawPosts.isEmpty {
            let parsed = WatchBridgeParser.parsePosts(from: rawPosts)
            if !parsed.isEmpty {
                capturedPostCount = parsed.count
                let pageURL = (dict["url"] as? String).flatMap(URL.init(string:)) ?? currentURL
                onFeedCaptured?(parsed, pageURL)
            }
        }
    }

    func clearSessionState() {
        dismissPopup()
        activeAccountID = nil
        canGoBack = false
        canGoForward = false
        isLoading = false
        estimatedProgress = 0
        currentURL = nil
        pageTitle = ""
        isSignedIn = false
        detectedHandle = ""
        capturedPostCount = 0
        lastError = nil
        pendingURL = nil
        pendingSessionKey = nil
    }

    fileprivate func presentPopup(_ popupWebView: WKWebView, initialURL: URL?) {
        dismissPopup()
        popupWebView.allowsBackForwardNavigationGestures = true
        popupWebView.isOpaque = false
        popupWebView.backgroundColor = .systemBackground
        popupWebView.scrollView.backgroundColor = .systemBackground
        popupWebView.scrollView.contentInsetAdjustmentBehavior = .automatic

        let session = PopupWebSession(webView: popupWebView, initialURL: initialURL)
        let coordinator = LiveWebPopupCoordinator(controller: self, session: session)
        session.coordinator = coordinator
        popupWebView.navigationDelegate = coordinator
        popupWebView.uiDelegate = coordinator
        coordinator.bind(webView: popupWebView)
        activePopup = session
    }

    fileprivate func attach(webView: WKWebView, accountID: UUID, sessionKey: String, fallbackURL: URL) {
        dismissPopup()
        let targetURL: URL
        if let pending = pendingURL, pendingSessionKey == nil || pendingSessionKey == sessionKey {
            targetURL = pending
            pendingURL = nil
            pendingSessionKey = nil
        } else {
            targetURL = fallbackURL
        }

        self.webView = webView
        self.activeAccountID = accountID
        self.activeSessionKey = sessionKey
        self.canGoBack = false
        self.canGoForward = false
        self.isLoading = true
        self.estimatedProgress = 0.08
        self.pageTitle = ""
        self.isSignedIn = false
        self.lastError = nil
        self.currentURL = targetURL

        checkAuthCookies()
        webView.load(URLRequest(url: targetURL))
    }

    fileprivate func detach(webView: WKWebView) {
        guard self.webView === webView else { return }
        dismissPopup()
        self.webView = nil
        self.activeAccountID = nil
        self.activeSessionKey = nil
    }

    fileprivate func syncMetrics(from webView: WKWebView) {
        guard self.webView === webView else { return }
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        isLoading = webView.isLoading
        estimatedProgress = webView.estimatedProgress
        if let url = webView.url, url.absoluteString != "about:blank" {
            let changed = (currentURL != url)
            currentURL = url
            if changed { checkAuthCookies() }
        }
        if let title = webView.title {
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { pageTitle = trimmed }
        }
    }

    fileprivate func recordNavigationStart(from webView: WKWebView) {
        guard self.webView === webView else { return }
        lastError = nil
        isLoading = true
    }

    fileprivate func recordNavigationFinish(from webView: WKWebView) {
        guard self.webView === webView else { return }
        lastError = nil
        syncMetrics(from: webView)
        checkAuthCookies()
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            self?.triggerImmediateExtract()
        }
    }

    fileprivate func recordNavigationError(_ error: Error, from webView: WKWebView) {
        guard self.webView === webView else { return }
        let nsError = error as NSError
        // Ignore expected cancellations (redirects, SPA transitions, policy-handled links, plug-in media loads).
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain" && (nsError.code == 102 || nsError.code == 204) { return }
        lastError = error.localizedDescription
        syncMetrics(from: webView)
    }
}

private enum WebNavPolicy {
    static let allowedWebSchemes: Set<String> = ["http", "https", "about", "data", "blob"]
    static let externalSchemes: Set<String> = ["mailto", "tel", "sms"]

    static func dispatchToMain(_ block: @escaping @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated(block)
        } else {
            Task { @MainActor in block() }
        }
    }

    static func evaluate(url: URL?) -> WKNavigationActionPolicy {
        guard let url, let scheme = url.scheme?.lowercased() else { return .allow }
        if allowedWebSchemes.contains(scheme) { return .allow }
        if externalSchemes.contains(scheme) {
            UIApplication.shared.open(url)
            return .cancel
        }
        // Block native app hijack deep links (reddit://, twitter://, x://, fb://, intent://) so sign-in stays in-app.
        return .cancel
    }

    @MainActor
    static func topMostViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let root = activeScene?.windows.first(where: \.isKeyWindow)?.rootViewController ?? activeScene?.windows.first?.rootViewController
        var current = root
        while let presented = current?.presentedViewController {
            current = presented
        }
        return current
    }

    @MainActor
    static func presentAlert(message: String, completion: @escaping () -> Void) {
        guard let presenter = topMostViewController() else {
            completion()
            return
        }
        let alert = UIAlertController(title: AppBrand.platformName, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completion() })
        presenter.present(alert, animated: true)
    }

    @MainActor
    static func presentConfirm(message: String, completion: @escaping (Bool) -> Void) {
        guard let presenter = topMostViewController() else {
            completion(false)
            return
        }
        let alert = UIAlertController(title: AppBrand.platformName, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completion(false) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completion(true) })
        presenter.present(alert, animated: true)
    }
}

fileprivate final class LiveWebPopupCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    weak var controller: LiveWebController?
    weak var session: PopupWebSession?
    private var observations: [NSKeyValueObservation] = []

    init(controller: LiveWebController, session: PopupWebSession) {
        self.controller = controller
        self.session = session
    }

    deinit {
        observations.forEach { $0.invalidate() }
    }

    func bind(webView: WKWebView) {
        observations = [
            webView.observe(\.url, options: [.new]) { [weak self] _, _ in
                WebNavPolicy.dispatchToMain { self?.session?.syncMetrics() }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] _, _ in
                WebNavPolicy.dispatchToMain { self?.session?.syncMetrics() }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] _, _ in
                WebNavPolicy.dispatchToMain { self?.session?.syncMetrics() }
            }
        ]
    }

    func unbind(webView: WKWebView) {
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        decisionHandler(WebNavPolicy.evaluate(url: navigationAction.request.url))
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        WebNavPolicy.dispatchToMain { [weak self] in
            self?.session?.syncMetrics()
            self?.controller?.checkAuthCookies()
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        WebNavPolicy.dispatchToMain { [weak self] in
            self?.session?.syncMetrics()
            self?.controller?.checkAuthCookies()
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        WebNavPolicy.dispatchToMain { [weak self] in
            guard let self else { return }
            if webView.url == nil, let fallback = self.session?.currentURL {
                webView.load(URLRequest(url: fallback))
            } else {
                webView.reload()
            }
        }
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if WebNavPolicy.evaluate(url: navigationAction.request.url) == .allow, navigationAction.request.url != nil {
            webView.load(navigationAction.request)
        }
        return nil
    }

    func webViewDidClose(_ webView: WKWebView) {
        WebNavPolicy.dispatchToMain { [weak self] in
            self?.controller?.dismissPopup(webView)
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        WebNavPolicy.dispatchToMain {
            WebNavPolicy.presentAlert(message: message, completion: completionHandler)
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        WebNavPolicy.dispatchToMain {
            WebNavPolicy.presentConfirm(message: message, completion: completionHandler)
        }
    }
}

struct PopupSocialWebView: UIViewRepresentable {
    let session: PopupWebSession

    func makeUIView(context: Context) -> WKWebView {
        session.webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct LiveSocialWebView: UIViewRepresentable {
    @ObservedObject var controller: LiveWebController
    let accountID: UUID
    let isEphemeral: Bool
    let sessionResetNonce: Int
    let initialURL: URL

    private var sessionKey: String {
        LiveWebController.sessionKey(accountID: accountID, isEphemeral: isEphemeral, nonce: sessionResetNonce)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = isEphemeral ? .nonPersistent() : WKWebsiteDataStore(forIdentifier: accountID)
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        let bridgeScript = WKUserScript(source: WristDOMBridgeScript.source, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        config.userContentController.addUserScript(bridgeScript)
        config.userContentController.add(WeakBridgeMessageProxy(target: context.coordinator), name: WristDOMBridgeScript.messageHandlerName)

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        webView.scrollView.keyboardDismissMode = .interactive

        let refreshControl = UIRefreshControl()
        refreshControl.addTarget(context.coordinator, action: #selector(Coordinator.handleRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl

        context.coordinator.bind(webView: webView, refreshControl: refreshControl)
        controller.attach(webView: webView, accountID: accountID, sessionKey: sessionKey, fallbackURL: initialURL)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.controller = controller
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.unbind(webView: uiView)
    }

    private final class WeakBridgeMessageProxy: NSObject, WKScriptMessageHandler {
        weak var target: Coordinator?
        init(target: Coordinator) { self.target = target }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.handleScriptMessage(message)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKHTTPCookieStoreObserver {
        weak var controller: LiveWebController?
        private weak var refreshControl: UIRefreshControl?
        private weak var observedCookieStore: WKHTTPCookieStore?
        private var observations: [NSKeyValueObservation] = []

        init(controller: LiveWebController) {
            self.controller = controller
        }

        deinit {
            observations.forEach { $0.invalidate() }
            observedCookieStore?.remove(self)
        }

        func handleScriptMessage(_ message: WKScriptMessage) {
            guard message.name == WristDOMBridgeScript.messageHandlerName,
                  let dict = message.body as? [String: Any] else { return }
            WebNavPolicy.dispatchToMain { [weak self] in
                self?.controller?.handleBridgePayload(dict)
            }
        }

        func bind(webView: WKWebView, refreshControl: UIRefreshControl) {
            self.refreshControl = refreshControl
            // Register after WKWebView creation so non-default/non-persistent cookie stores fire updates reliably.
            let cookieStore = webView.configuration.websiteDataStore.httpCookieStore
            cookieStore.add(self)
            observedCookieStore = cookieStore

            observations = [
                webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
                    WebNavPolicy.dispatchToMain { self?.controller?.syncMetrics(from: wv) }
                },
                webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
                    WebNavPolicy.dispatchToMain {
                        self?.controller?.syncMetrics(from: wv)
                        if !wv.isLoading { self?.refreshControl?.endRefreshing() }
                    }
                },
                webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
                    WebNavPolicy.dispatchToMain { self?.controller?.syncMetrics(from: wv) }
                },
                webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
                    WebNavPolicy.dispatchToMain { self?.controller?.syncMetrics(from: wv) }
                },
                webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
                    WebNavPolicy.dispatchToMain { self?.controller?.syncMetrics(from: wv) }
                },
                webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
                    WebNavPolicy.dispatchToMain { self?.controller?.syncMetrics(from: wv) }
                }
            ]
        }

        func unbind(webView: WKWebView) {
            observations.forEach { $0.invalidate() }
            observations.removeAll()
            observedCookieStore?.remove(self)
            observedCookieStore = nil
            webView.configuration.userContentController.removeScriptMessageHandler(forName: WristDOMBridgeScript.messageHandlerName)
            refreshControl?.endRefreshing()
            refreshControl?.removeTarget(self, action: nil, for: .valueChanged)
            webView.scrollView.refreshControl = nil
            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
            if let targetController = controller {
                WebNavPolicy.dispatchToMain { targetController.detach(webView: webView) }
            }
        }

        @objc func handleRefresh(_ sender: UIRefreshControl) {
            WebNavPolicy.dispatchToMain { [weak self] in
                self?.controller?.reload()
            }
        }

        // MARK: - WKHTTPCookieStoreObserver

        func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
            WebNavPolicy.dispatchToMain { [weak self] in
                self?.controller?.checkAuthCookies()
            }
        }

        // MARK: - WKNavigationDelegate

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            decisionHandler(WebNavPolicy.evaluate(url: navigationAction.request.url))
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            WebNavPolicy.dispatchToMain { [weak self] in
                self?.controller?.recordNavigationStart(from: webView)
            }
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            WebNavPolicy.dispatchToMain { [weak self] in
                self?.controller?.syncMetrics(from: webView)
                self?.controller?.checkAuthCookies()
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            WebNavPolicy.dispatchToMain { [weak self] in
                self?.refreshControl?.endRefreshing()
                self?.controller?.recordNavigationFinish(from: webView)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            WebNavPolicy.dispatchToMain { [weak self] in
                self?.refreshControl?.endRefreshing()
                self?.controller?.recordNavigationError(error, from: webView)
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            WebNavPolicy.dispatchToMain { [weak self] in
                self?.refreshControl?.endRefreshing()
                self?.controller?.recordNavigationError(error, from: webView)
            }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            WebNavPolicy.dispatchToMain { [weak self] in
                self?.controller?.reload()
            }
        }

        // MARK: - WKUIDelegate

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(),
               !WebNavPolicy.allowedWebSchemes.contains(scheme) {
                if WebNavPolicy.externalSchemes.contains(scheme) {
                    UIApplication.shared.open(url)
                }
                return nil
            }
            // Return a child WKWebView sharing WebKit's configuration (isolated data store + window.opener)
            // so blank/JS-navigated OAuth popups (Google, Apple, X, Reddit) complete without being dropped.
            guard Thread.isMainThread, let controller else { return nil }
            let popup = WKWebView(frame: .zero, configuration: configuration)
            MainActor.assumeIsolated {
                controller.presentPopup(popup, initialURL: navigationAction.request.url)
            }
            return popup
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping () -> Void
        ) {
            WebNavPolicy.dispatchToMain {
                WebNavPolicy.presentAlert(message: message, completion: completionHandler)
            }
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (Bool) -> Void
        ) {
            WebNavPolicy.dispatchToMain {
                WebNavPolicy.presentConfirm(message: message, completion: completionHandler)
            }
        }
    }
}
