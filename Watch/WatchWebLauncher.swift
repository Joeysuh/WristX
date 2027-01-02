import AuthenticationServices
import Combine
import Foundation
import WatchKit

@MainActor
final class WatchWebLauncher: ObservableObject {
    @Published var isOpening = false
    @Published var lastError: String?

    private var currentSession: ASWebAuthenticationSession?
    private var pendingOpenTask: Task<Void, Never>?

    func open(url: URL, ephemeral: Bool, hapticsEnabled: Bool = true) {
        pendingOpenTask?.cancel()
        pendingOpenTask = nil
        currentSession?.cancel()
        currentSession = nil
        lastError = nil
        isOpening = true
        WatchHaptic.play(.click, enabled: hapticsEnabled)

        let completion: ASWebAuthenticationSession.CompletionHandler = { [weak self] _, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isOpening = false
                self.currentSession = nil
                if let authError = error as? ASWebAuthenticationSessionError,
                   authError.code == .canceledLogin { return }
                if let error { self.lastError = error.localizedDescription }
            }
        }

        let session: ASWebAuthenticationSession
        if #available(watchOS 10.4, *) {
            session = ASWebAuthenticationSession(
                url: url,
                callback: .customScheme(AppBrand.callbackScheme),
                completionHandler: completion
            )
        } else {
            session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: AppBrand.callbackScheme,
                completionHandler: completion
            )
        }

        session.prefersEphemeralWebBrowserSession = ephemeral
        currentSession = session

        if !session.start() {
            isOpening = false
            currentSession = nil
            lastError = "Could not start live web session."
        }
    }

    func openAfterDismiss(url: URL, ephemeral: Bool, hapticsEnabled: Bool) {
        pendingOpenTask?.cancel()
        pendingOpenTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            self?.open(url: url, ephemeral: ephemeral, hapticsEnabled: hapticsEnabled)
        }
    }

    func clearError() { lastError = nil }
}
