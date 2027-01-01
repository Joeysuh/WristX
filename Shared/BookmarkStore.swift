import Combine
import Foundation
import WatchConnectivity

final class BookmarkStore: NSObject, ObservableObject {
    @Published private(set) var bookmarks: [FeedBookmark]
    @Published var syncStatus: String = "Standalone"

    private let storageKey = "\(AppBrand.storagePrefix).bookmarks.v2"
    private let contextKey = "bookmarks_json"
    private var sessionActivated = false

    override init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([FeedBookmark].self, from: data),
           !decoded.isEmpty {
            self.bookmarks = decoded
        } else {
            self.bookmarks = AppBrand.defaultBookmarks
        }
        super.init()
    }

    func activateConnectivityIfNeeded() {
        guard !sessionActivated, WCSession.isSupported() else { return }
        sessionActivated = true
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func add(_ bookmark: FeedBookmark) {
        if bookmarks.contains(where: { $0.urlString.caseInsensitiveCompare(bookmark.urlString) == .orderedSame }) {
            return
        }
        bookmarks.append(bookmark)
        persistAndSync()
    }

    func delete(at offsets: IndexSet) {
        for idx in offsets.sorted(by: >) where bookmarks.indices.contains(idx) {
            bookmarks.remove(at: idx)
        }
        if bookmarks.isEmpty {
            bookmarks = AppBrand.defaultBookmarks
        }
        persistAndSync()
    }

    func resetDefaults() {
        bookmarks = AppBrand.defaultBookmarks
        persistAndSync()
    }

    func pushToCounterpart() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            activateConnectivityIfNeeded()
            return
        }
        guard let data = try? JSONEncoder().encode(bookmarks) else { return }
        do {
            try session.updateApplicationContext([contextKey: data])
            syncStatus = "Synced"
        } catch {
            syncStatus = "Sync pending"
        }
    }

    private func persistAndSync() {
        if let data = try? JSONEncoder().encode(bookmarks) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
        pushToCounterpart()
    }

    private func applyIncomingContext(_ context: [String: Any]) {
        guard let data = context[contextKey] as? Data,
              let incoming = try? JSONDecoder().decode([FeedBookmark].self, from: data),
              !incoming.isEmpty else {
            return
        }
        DispatchQueue.main.async {
            self.bookmarks = incoming
            UserDefaults.standard.set(data, forKey: self.storageKey)
            self.syncStatus = "Synced"
        }
    }
}

extension BookmarkStore: WCSessionDelegate {
    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        DispatchQueue.main.async {
            if activationState == .activated {
                self.syncStatus = "Ready"
                let existing = session.receivedApplicationContext
                if !existing.isEmpty {
                    self.applyIncomingContext(existing)
                }
            }
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        applyIncomingContext(applicationContext)
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    #endif
}
