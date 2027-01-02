import Combine
import Foundation
import WatchConnectivity
#if os(iOS)
import WebKit
#endif

@MainActor
final class AppStore: NSObject, ObservableObject {
    @Published var settings: WatchQOLSettings {
        didSet {
            if settings != oldValue {
                syncCredentialsBackToActiveAccountIfNeeded()
                recomputeVisiblePosts()
            }
        }
    }
    @Published var accounts: [AccountProfile]
    @Published var activeAccountID: UUID?
    @Published var channels: [FeedChannel]
    @Published var activeChannel: FeedChannel
    @Published var posts: [SocialPost] { didSet { recomputeVisiblePosts() } }
    @Published private(set) var visiblePosts: [SocialPost] = []
    @Published var savedPosts: [SocialPost]
    /// Offline Read Later / Watch Queue, synced to counterpart (capped for WatchConnectivity safety).
    @Published var queuedPosts: [SocialPost]
    /// Per-account read tracking, persisted locally and capped to 300 IDs.
    @Published private(set) var readPostIDs: Set<String>
    @Published private(set) var postsReadToday: Int
    /// Strictly device-local & account-local search history. NEVER sent over WatchConnectivity or backups!
    @Published private(set) var localSearches: [DeviceSearchEntry] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var hasMorePages = false
    @Published var loadingCommentsForPostID: String?
    @Published var toastMessage: String?
    @Published var toastIsError = false
    @Published var syncStatus = "Standalone"
    @Published var lastTestResult: ConnectionTestResult?
    @Published var isTestingConnection = false

    private let client = FeedAPIClient()
    private var nextCursor: String?
    private var sessionActivated = false
    private var hasPendingSync = false
    private var syncDebounceTask: Task<Void, Never>?
    private var toastDismissTask: Task<Void, Never>?
    private var diskSaveTask: Task<Void, Never>?
    private var isApplyingRemoteContext = false
    private var isSwitchingAccount = false
    private var readPostOrder: [String]
    private var readTodayDate: String

    private static let maxReadHistory = 300
    private static let maxSaved = 30
    private static let maxQueue = 25
    private static let maxSearches = 25
    nonisolated private static let contextKey = "sync_payload_v2"
    static let defaultStorageBucketID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    private static let settingsKey = "\(AppBrand.storagePrefix).settings"
    private static let accountsKey = "\(AppBrand.storagePrefix).accounts"
    private static let activeAccountKey = "\(AppBrand.storagePrefix).activeAccountID"
    private static let channelsKey = "\(AppBrand.storagePrefix).channels"
    private static let readTodayCountKey = "\(AppBrand.storagePrefix).stats.readTodayCount"
    private static let readTodayDateKey = "\(AppBrand.storagePrefix).stats.readTodayDate"

    var unreadCount: Int { posts.filter { !readPostIDs.contains($0.id) }.count }
    var activeAccount: AccountProfile? {
        guard let id = activeAccountID else { return nil }
        return accounts.first { $0.id == id }
    }
    var storageAccountID: UUID { activeAccountID ?? Self.defaultStorageBucketID }
    var activeAccountDisplayName: String { activeAccount?.label ?? AppBrand.platformName }
    var shouldUseEphemeralWebSession: Bool { (activeAccount?.ephemeralWebSession ?? false) || !settings.staySignedInWeb }

    private static func isLegacyPlaceholderAccount(_ account: AccountProfile) -> Bool {
        AppBrand.legacyPlaceholderAccountLabels.contains(account.label.trimmed)
            && account.handle.trimmed.isEmpty
            && !account.hasLiveNativeSource
    }

    override init() {
        let defaults = UserDefaults.standard
        var loadedSettings = Self.loadJSON(WatchQOLSettings.self, key: Self.settingsKey) ?? WatchQOLSettings()
        let rawLoadedAccounts = Self.loadJSON([AccountProfile].self, key: Self.accountsKey) ?? AppBrand.defaultAccounts
        let loadedAccounts = rawLoadedAccounts.filter { !Self.isLegacyPlaceholderAccount($0) }
        if loadedAccounts.count != rawLoadedAccounts.count {
            Self.saveJSON(loadedAccounts, key: Self.accountsKey)
        }
        let resolvedID: UUID? = defaults.string(forKey: Self.activeAccountKey)
            .flatMap(UUID.init(uuidString:))
            .flatMap { id in loadedAccounts.contains { $0.id == id } ? id : nil }
            ?? loadedAccounts.first?.id
        if let activeID = resolvedID, let active = loadedAccounts.first(where: { $0.id == activeID }) {
            loadedSettings.apiToken = active.apiToken
            loadedSettings.refreshToken = active.refreshToken
            loadedSettings.accountDID = active.accountDID
            loadedSettings.instanceHost = active.instanceHost
            loadedSettings.customFeedURL = active.customFeedURL
        }
        let loadedChannels = Self.loadJSON([FeedChannel].self, key: Self.channelsKey).flatMap { $0.isEmpty ? nil : $0 }
            ?? AppBrand.defaultChannels
        let bucketID = resolvedID ?? Self.defaultStorageBucketID
        let snapshot = Self.loadAccountSnapshot(id: bucketID)
        let today = Self.todayDateString()
        let loadedReadToday: Int
        if defaults.string(forKey: Self.readTodayDateKey) == today {
            loadedReadToday = max(0, defaults.integer(forKey: Self.readTodayCountKey))
        } else {
            loadedReadToday = 0
            defaults.set(today, forKey: Self.readTodayDateKey)
            defaults.set(0, forKey: Self.readTodayCountKey)
        }

        self.settings = loadedSettings
        self.accounts = loadedAccounts
        self.activeAccountID = resolvedID
        self.channels = loadedChannels
        self.activeChannel = loadedChannels[0]
        self.savedPosts = snapshot.saved
        self.queuedPosts = snapshot.queued
        self.readPostOrder = snapshot.readOrder
        self.readPostIDs = Set(snapshot.readOrder)
        self.posts = snapshot.posts
        self.localSearches = snapshot.searches
        self.readTodayDate = today
        self.postsReadToday = loadedReadToday
        super.init()
        recomputeVisiblePosts()
        prefetchMedia(around: 0)
    }

    private func recomputeVisiblePosts() {
        let keywords = settings.mutedKeywords.map { $0.trimmed.lowercased() }.filter { !$0.isEmpty }
        visiblePosts = posts.filter { post in
            if settings.mediaOnly && !post.hasMedia { return false }
            if settings.hideReposts && post.isRepostItem { return false }
            if settings.hideReadPosts && readPostIDs.contains(post.id) { return false }
            if !keywords.isEmpty {
                let hay = Self.searchableText(for: post)
                if keywords.contains(where: { hay.contains($0) }) { return false }
            }
            return true
        }
    }

    private static func searchableText(for post: SocialPost) -> String {
        "\(post.title ?? "") \(post.body) \(post.author) \(post.handle) \(post.community ?? "") \(post.flairText ?? "") \(post.externalLinkDomain ?? "")".lowercased()
    }

    private func syncCredentialsBackToActiveAccountIfNeeded() {
        guard !isSwitchingAccount, !isApplyingRemoteContext,
              let activeID = activeAccountID,
              let idx = accounts.firstIndex(where: { $0.id == activeID }) else { return }
        if accounts[idx].apiToken != settings.apiToken ||
            accounts[idx].refreshToken != settings.refreshToken ||
            accounts[idx].accountDID != settings.accountDID ||
            accounts[idx].instanceHost != settings.instanceHost ||
            accounts[idx].customFeedURL != settings.customFeedURL {
            accounts[idx].apiToken = settings.apiToken
            accounts[idx].refreshToken = settings.refreshToken
            accounts[idx].accountDID = settings.accountDID
            accounts[idx].instanceHost = settings.instanceHost
            accounts[idx].customFeedURL = settings.customFeedURL
        }
    }

    // MARK: - Native Sign-In & Multi-Account Switching (Auto-Synced to Watch)

    @discardableResult
    func signInNativeAccount(identifier: String, secret: String, instanceHost: String = AppBrand.defaultInstanceHost, totp: String = "") async throws -> AccountProfile {
        let result = try await client.signIn(identifier: identifier, secret: secret, instanceHost: instanceHost, totp: totp)
        let colorHex = AccountProfile.paletteHexes[accounts.count % AccountProfile.paletteHexes.count]
        if let idx = accounts.firstIndex(where: {
            $0.handle.caseInsensitiveCompare(result.handle) == .orderedSame &&
            $0.instanceHost.caseInsensitiveCompare(result.instanceHost) == .orderedSame
        }) {
            accounts[idx].label = result.label
            accounts[idx].apiToken = result.accessToken
            accounts[idx].refreshToken = result.refreshToken
            accounts[idx].accountDID = result.accountDID
            accounts[idx].instanceHost = result.instanceHost
            let updated = accounts[idx]
            if activeAccountID == updated.id {
                isSwitchingAccount = true
                settings.apiToken = updated.apiToken
                settings.refreshToken = updated.refreshToken
                settings.accountDID = updated.accountDID
                settings.instanceHost = updated.instanceHost
                isSwitchingAccount = false
                persistAndSync(immediate: true)
            } else {
                switchAccount(to: updated.id)
            }
            showToast("Signed in as \(updated.label) · Synced to Watch", isError: false)
            await refreshFeed()
            return updated
        } else {
            let profile = AccountProfile(
                label: result.label,
                handle: result.handle,
                colorHex: colorHex,
                apiToken: result.accessToken,
                refreshToken: result.refreshToken,
                accountDID: result.accountDID,
                instanceHost: result.instanceHost
            )
            accounts.append(profile)
            switchAccount(to: profile.id)
            showToast("Signed in as \(profile.label) · Synced to Watch", isError: false)
            await refreshFeed()
            return profile
        }
    }

    func switchAccount(to id: UUID?) {
        guard id != activeAccountID else { return }
        let target = id.flatMap { targetID in accounts.first { $0.id == targetID } }
        if id != nil && target == nil { return }

        isSwitchingAccount = true
        defer { isSwitchingAccount = false }

        activeAccountID = target?.id
        settings.apiToken = target?.apiToken ?? ""
        settings.refreshToken = target?.refreshToken ?? ""
        settings.accountDID = target?.accountDID ?? ""
        settings.instanceHost = target?.instanceHost ?? ""
        settings.customFeedURL = target?.customFeedURL ?? ""
        nextCursor = nil
        hasMorePages = false
        lastTestResult = nil

        applyAccountSnapshot(Self.loadAccountSnapshot(id: target?.id ?? Self.defaultStorageBucketID))
        persistAndSync(immediate: true)
        if let target {
            showToast("Switched to \(target.label)", isError: false)
        }
    }

    func addAccount(label: String, handle: String = "", colorHex: String, apiToken: String = "", customFeedURL: String = "", ephemeralWebSession: Bool = false) {
        let cleanLabel = label.trimmed
        guard !cleanLabel.isEmpty else { return }
        let profile = AccountProfile(
            label: cleanLabel,
            handle: handle.trimmed,
            colorHex: colorHex,
            apiToken: apiToken.trimmed,
            customFeedURL: customFeedURL.trimmed,
            ephemeralWebSession: ephemeralWebSession
        )
        accounts.append(profile)
        switchAccount(to: profile.id)
    }

    func updateActiveAccount(label: String, handle: String, colorHex: String, ephemeralWebSession: Bool) {
        guard let activeID = activeAccountID,
              let idx = accounts.firstIndex(where: { $0.id == activeID }) else { return }
        if !label.trimmed.isEmpty { accounts[idx].label = label.trimmed }
        accounts[idx].handle = handle.trimmed
        accounts[idx].colorHex = colorHex
        accounts[idx].ephemeralWebSession = ephemeralWebSession
        persistAndSync(immediate: true)
    }

    func deleteAccount(id: UUID) {
        let wasActive = (id == activeAccountID)
        accounts.removeAll { $0.id == id }
        let defaults = UserDefaults.standard
        for bucket in ["deviceOnly.searches", "saved", "queue", "read"] {
            defaults.removeObject(forKey: Self.accountKey(bucket, id))
        }
        if let url = Self.cacheURL(for: id) { try? FileManager.default.removeItem(at: url) }
        #if os(iOS)
        Task { await Self.purgeWebDataStore(for: id, deleteContainer: true) }
        #endif
        if wasActive {
            switchAccount(to: accounts.first?.id)
        } else {
            persistAndSync(immediate: true)
        }
    }

    #if os(iOS)
    static func existingWebDataStoreIDs() async -> Set<UUID> {
        await withCheckedContinuation { continuation in
            WKWebsiteDataStore.fetchAllDataStoreIdentifiers { identifiers in
                continuation.resume(returning: Set(identifiers))
            }
        }
    }

    static func purgeWebDataStore(for id: UUID, deleteContainer: Bool) async {
        let existing = await existingWebDataStoreIDs()
        if existing.contains(id) {
            let dataStore = WKWebsiteDataStore(forIdentifier: id)
            await dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        }
        guard deleteContainer else { return }
        // Yield briefly so SwiftUI can dismantle any WKWebView holding this store before deleting its directory.
        for attempt in 0..<3 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 250_000_000) }
            do {
                try await WKWebsiteDataStore.remove(forIdentifier: id)
                return
            } catch {
                continue
            }
        }
    }

    func clearWebSession(for accountID: UUID) async {
        let store = WKWebsiteDataStore(forIdentifier: accountID)
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        showToast("Signed out & cleared session cookies", isError: false)
    }
    #endif

    func searchHistoryCount(for accountID: UUID) -> Int {
        accountID == storageAccountID ? localSearches.count : Self.loadLocalSearches(accountID: accountID).count
    }

    func savedCount(for accountID: UUID) -> Int {
        accountID == storageAccountID ? savedPosts.count : (Self.loadJSON([SocialPost].self, key: Self.accountKey("saved", accountID))?.count ?? 0)
    }

    // MARK: - Device-Isolated Search (NEVER synced between Watch & iPhone)

    func recordLocalSearch(_ rawQuery: String) {
        let trimmed = rawQuery.trimmed
        guard !trimmed.isEmpty else { return }
        localSearches.removeAll { $0.query.caseInsensitiveCompare(trimmed) == .orderedSame }
        localSearches.insert(DeviceSearchEntry(query: trimmed), at: 0)
        if localSearches.count > Self.maxSearches { localSearches = Array(localSearches.prefix(Self.maxSearches)) }
        Self.saveJSON(localSearches, key: Self.accountKey("deviceOnly.searches", storageAccountID))
    }

    func removeLocalSearch(at offsets: IndexSet) {
        Self.remove(offsets, from: &localSearches)
        Self.saveJSON(localSearches, key: Self.accountKey("deviceOnly.searches", storageAccountID))
    }

    func clearLocalSearches() {
        localSearches = []
        Self.saveJSON(localSearches, key: Self.accountKey("deviceOnly.searches", storageAccountID))
        showToast("Cleared device search history", isError: false)
    }

    func searchCachedPosts(query: String) -> [SocialPost] {
        let needle = query.trimmed.lowercased()
        guard !needle.isEmpty else { return [] }
        var seen = Set<String>()
        return (posts + savedPosts + queuedPosts).filter {
            seen.insert($0.id).inserted && Self.searchableText(for: $0).contains(needle)
        }
    }

    func runLiveNativeSearch(query: String) async -> [SocialPost] {
        let trimmed = query.trimmed
        guard !trimmed.isEmpty else { return [] }
        recordLocalSearch(trimmed)
        do {
            let results = try await withTokenRefresh { current in
                try await client.searchPosts(query: trimmed, settings: current)
            }
            return results.isEmpty ? searchCachedPosts(query: trimmed) : results
        } catch {
            showToast(error.localizedDescription, isError: true)
            return searchCachedPosts(query: trimmed)
        }
    }

    // MARK: - Read Tracking & Daily Stats

    func isRead(_ postID: String) -> Bool { readPostIDs.contains(postID) }

    func markAsRead(postID: String) {
        ensureDailyCounterCurrent()
        guard readPostIDs.insert(postID).inserted else { return }
        readPostOrder.append(postID)
        commitReadChanges(delta: 1)
    }

    func markAllRead() {
        ensureDailyCounterCurrent()
        var added = 0
        for post in posts where readPostIDs.insert(post.id).inserted {
            readPostOrder.append(post.id)
            added += 1
        }
        if added > 0 { commitReadChanges(delta: added) }
        showToast(added > 0 ? "Marked \(added) posts read" : "All posts already read", isError: false)
    }

    func clearReadHistory() {
        readPostOrder = []
        readPostIDs = []
        Self.saveJSON(readPostOrder, key: Self.accountKey("read", storageAccountID))
        recomputeVisiblePosts()
        showToast("Cleared read history", isError: false)
    }

    private func commitReadChanges(delta: Int) {
        if readPostOrder.count > Self.maxReadHistory {
            let overflow = readPostOrder.count - Self.maxReadHistory
            for id in readPostOrder.prefix(overflow) { readPostIDs.remove(id) }
            readPostOrder.removeFirst(overflow)
        }
        postsReadToday += delta
        Self.saveJSON(Array(readPostOrder.suffix(Self.maxReadHistory)), key: Self.accountKey("read", storageAccountID))
        persistDailyReadCounter()
        if settings.hideReadPosts { recomputeVisiblePosts() }
    }

    private func ensureDailyCounterCurrent() {
        let today = Self.todayDateString()
        guard readTodayDate != today else { return }
        readTodayDate = today
        postsReadToday = 0
        persistDailyReadCounter()
    }

    private func persistDailyReadCounter() {
        UserDefaults.standard.set(readTodayDate, forKey: Self.readTodayDateKey)
        UserDefaults.standard.set(postsReadToday, forKey: Self.readTodayCountKey)
    }

    // MARK: - Offline Read Later / Watch Queue

    func isQueued(_ postID: String) -> Bool { queuedPosts.contains { $0.id == postID } }

    func toggleQueue(postID: String) {
        if isQueued(postID) {
            queuedPosts.removeAll { $0.id == postID }
            showToast("Removed from Queue", isError: false)
        } else {
            guard let post = findPost(id: postID) else { return }
            queuedPosts.insert(post, at: 0)
            if queuedPosts.count > Self.maxQueue { queuedPosts = Array(queuedPosts.prefix(Self.maxQueue)) }
            if !post.allImageURLs.isEmpty {
                WatchImageCache.shared.prefetch(urls: Array(post.allImageURLs.prefix(2)), maxPixelSize: settings.mediaQuality.cardImageMaxPixels)
            }
            showToast("Added to Read Queue", isError: false)
        }
        Self.saveJSON(Array(queuedPosts.prefix(Self.maxQueue)), key: Self.accountKey("queue", storageAccountID))
        scheduleSyncToCounterpart(immediate: false)
    }

    private func makeWebPagePost(title: String, urlString: String, isBookmarked: Bool) -> SocialPost? {
        let cleanURL = urlString.trimmed
        guard !cleanURL.isEmpty,
              let url = URL(string: cleanURL),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        let cleanTitle = title.trimmed.isEmpty ? (url.host ?? AppBrand.platformName) : title.trimmed
        return SocialPost(
            id: "web-\(cleanURL.lowercased())",
            author: activeAccount?.label ?? AppBrand.platformName,
            handle: activeAccount?.displaySubtitle ?? (url.host ?? AppBrand.platformName),
            avatarInitials: activeAccount?.badgeInitial ?? String(AppBrand.platformName.prefix(1)).uppercased(),
            avatarColorHex: activeAccount?.colorHex ?? (AppBrand.isMicroblog ? "1d9bf0" : "ff4500"),
            community: url.host,
            relativeTime: "now",
            title: cleanTitle,
            body: cleanURL,
            externalLinkURLString: cleanURL,
            externalLinkDomain: UniversalFeedParser.cleanDomain(from: url),
            webURLString: cleanURL,
            isBookmarked: isBookmarked
        )
    }

    func queueWebPage(title: String, urlString: String) {
        guard let item = makeWebPagePost(title: title, urlString: urlString, isBookmarked: false) else { return }
        if queuedPosts.contains(where: { $0.id == item.id || $0.webURLString.caseInsensitiveCompare(item.webURLString) == .orderedSame }) {
            showToast("Already in Watch Queue", isError: false)
            return
        }
        queuedPosts.insert(item, at: 0)
        if queuedPosts.count > Self.maxQueue { queuedPosts = Array(queuedPosts.prefix(Self.maxQueue)) }
        Self.saveJSON(Array(queuedPosts.prefix(Self.maxQueue)), key: Self.accountKey("queue", storageAccountID))
        scheduleSyncToCounterpart(immediate: true)
        showToast("Sent to Apple Watch Queue", isError: false)
    }

    func saveWebPage(title: String, urlString: String) {
        guard let item = makeWebPagePost(title: title, urlString: urlString, isBookmarked: true) else { return }
        if savedPosts.contains(where: { $0.id == item.id || $0.webURLString.caseInsensitiveCompare(item.webURLString) == .orderedSame }) {
            showToast("Already saved", isError: false)
            return
        }
        savedPosts.insert(item, at: 0)
        if savedPosts.count > Self.maxSaved { savedPosts = Array(savedPosts.prefix(Self.maxSaved)) }
        Self.saveJSON(Array(savedPosts.prefix(Self.maxSaved)), key: Self.accountKey("saved", storageAccountID))
        scheduleSyncToCounterpart(immediate: false)
        showToast("Saved to Library", isError: false)
    }

    func removeQueuedPost(at offsets: IndexSet) {
        Self.remove(offsets, from: &queuedPosts)
        Self.saveJSON(Array(queuedPosts.prefix(Self.maxQueue)), key: Self.accountKey("queue", storageAccountID))
        scheduleSyncToCounterpart(immediate: false)
    }

    // MARK: - Token Auto-Refresh & Feed Pagination

    private func withTokenRefresh<T>(_ work: (WatchQOLSettings) async throws -> T) async throws -> T {
        do {
            return try await work(settings)
        } catch APIError.unauthorized where !settings.refreshToken.trimmed.isEmpty {
            if let renewed = try? await client.refreshSessionIfNeeded(settings: settings) {
                isSwitchingAccount = true
                settings.apiToken = renewed.accessToken
                settings.refreshToken = renewed.refreshToken
                if let activeID = activeAccountID, let idx = accounts.firstIndex(where: { $0.id == activeID }) {
                    accounts[idx].apiToken = renewed.accessToken
                    accounts[idx].refreshToken = renewed.refreshToken
                }
                isSwitchingAccount = false
                persistAndSync(immediate: true)
                return try await work(settings)
            }
            throw APIError.unauthorized
        }
    }

    func refreshFeed(channel: FeedChannel? = nil) async {
        if let channel { activeChannel = channel }
        isLoading = true
        nextCursor = nil
        hasMorePages = false
        defer { isLoading = false }

        do {
            let page = try await withTokenRefresh { current in
                try await client.fetchFeed(channel: activeChannel, settings: current)
            }
            let savedIds = Set(savedPosts.map(\.id))
            posts = page.posts.map { var p = $0; p.isBookmarked = savedIds.contains(p.id); return p }
            nextCursor = page.nextCursor
            hasMorePages = page.nextCursor != nil
            scheduleDiskCacheSave(posts)
            prefetchMedia(around: 0)
            showToast("Updated \(posts.count) posts", isError: false)
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func loadMoreIfNeeded() async {
        guard !isLoading, !isLoadingMore, let cursor = nextCursor, !cursor.isEmpty else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }

        do {
            let page = try await withTokenRefresh { current in
                try await client.fetchFeed(channel: activeChannel, settings: current, cursor: cursor)
            }
            let existingIds = Set(posts.map(\.id))
            let savedIds = Set(savedPosts.map(\.id))
            let fresh = page.posts.compactMap { item -> SocialPost? in
                guard !existingIds.contains(item.id) else { return nil }
                var copy = item
                copy.isBookmarked = savedIds.contains(copy.id)
                return copy
            }
            let prevCount = posts.count
            posts.append(contentsOf: fresh)
            nextCursor = page.nextCursor
            hasMorePages = page.nextCursor != nil
            scheduleDiskCacheSave(posts)
            if !fresh.isEmpty { prefetchMedia(around: prevCount) }
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func loadComments(for postID: String) async {
        guard let target = findPost(id: postID) else { return }
        loadingCommentsForPostID = postID
        defer { if loadingCommentsForPostID == postID { loadingCommentsForPostID = nil } }

        guard let loaded = try? await withTokenRefresh({ current in
            try await client.fetchComments(for: target, settings: current)
        }), !loaded.isEmpty else { return }
        mutatePost(id: postID) { p in
            let loadedIds = Set(loaded.map(\.id))
            p.comments = p.comments.filter { !loadedIds.contains($0.id) && $0.relativeTime == "now" } + loaded
        }
        persistCollections()
    }

    func prefetchMedia(around index: Int) {
        let items = visiblePosts
        guard !items.isEmpty else { return }
        let lower = max(0, index)
        let upper = min(items.count - 1, index + 2)
        guard lower <= upper else { return }
        let urls = (lower...upper).flatMap { items[$0].allImageURLs.prefix(2) }
        WatchImageCache.shared.prefetch(urls: urls, maxPixelSize: settings.mediaQuality.cardImageMaxPixels)
    }

    func testAPIConnection() async {
        isTestingConnection = true
        defer { isTestingConnection = false }
        lastTestResult = await client.testConnection(settings: settings)
    }

    // MARK: - Post Actions (Synced across Feed + Saved + Read Queue, with rollback)

    func findPost(id: String) -> SocialPost? {
        posts.first { $0.id == id } ?? savedPosts.first { $0.id == id } ?? queuedPosts.first { $0.id == id }
    }

    private func mutatePost(id: String, _ mutation: (inout SocialPost) -> Void) {
        if let i = posts.firstIndex(where: { $0.id == id }) { mutation(&posts[i]) }
        if let i = savedPosts.firstIndex(where: { $0.id == id }) { mutation(&savedPosts[i]) }
        if let i = queuedPosts.firstIndex(where: { $0.id == id }) { mutation(&queuedPosts[i]) }
    }

    private func performOptimisticUpdate(
        postID: String,
        apply: (inout SocialPost) -> Void,
        rollback: @escaping (inout SocialPost) -> Void,
        remote: @escaping (SocialPost, WatchQOLSettings) async throws -> Void
    ) {
        mutatePost(id: postID, apply)
        guard let updated = findPost(id: postID) else { return }
        persistCollections()
        Task {
            do {
                try await withTokenRefresh { current in
                    try await remote(updated, current)
                }
            } catch {
                mutatePost(id: postID, rollback)
                persistCollections()
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func toggleLike(postID: String) {
        guard let before = findPost(id: postID) else { return }
        performOptimisticUpdate(
            postID: postID,
            apply: { p in
                p.isLiked.toggle()
                if p.isLiked {
                    p.likeCount += before.isDownvoted ? 2 : 1
                    p.isDownvoted = false
                } else {
                    p.likeCount = max(0, p.likeCount - 1)
                }
            },
            rollback: { p in
                p.isLiked = before.isLiked
                p.isDownvoted = before.isDownvoted
                p.likeCount = before.likeCount
                p.viewerLikeURI = before.viewerLikeURI
            },
            remote: { [weak self, client] post, current in
                let newURI = try await client.toggleLike(post: post, nowLiked: post.isLiked, settings: current)
                self?.mutatePost(id: postID) { $0.viewerLikeURI = post.isLiked ? newURI : nil }
            }
        )
    }

    func toggleDownvote(postID: String) {
        guard let before = findPost(id: postID) else { return }
        performOptimisticUpdate(
            postID: postID,
            apply: { p in
                p.isDownvoted.toggle()
                if p.isDownvoted {
                    p.likeCount -= before.isLiked ? 2 : 1
                    p.isLiked = false
                } else {
                    p.likeCount += 1
                }
            },
            rollback: { p in
                p.isLiked = before.isLiked
                p.isDownvoted = before.isDownvoted
                p.likeCount = before.likeCount
            },
            remote: { [client] post, current in
                try await client.toggleDownvote(post: post, nowDownvoted: post.isDownvoted, settings: current)
            }
        )
    }

    func toggleRepost(postID: String) {
        guard AppBrand.isMicroblog, let before = findPost(id: postID) else { return }
        performOptimisticUpdate(
            postID: postID,
            apply: { p in
                p.isReposted.toggle()
                p.repostCount = max(0, p.repostCount + (p.isReposted ? 1 : -1))
            },
            rollback: { p in
                p.isReposted = before.isReposted
                p.repostCount = before.repostCount
                p.viewerRepostURI = before.viewerRepostURI
            },
            remote: { [weak self, client] post, current in
                let newURI = try await client.toggleRepost(post: post, nowReposted: post.isReposted, settings: current)
                self?.mutatePost(id: postID) { $0.viewerRepostURI = post.isReposted ? newURI : nil }
            }
        )
    }

    func toggleBookmark(postID: String) {
        guard let before = findPost(id: postID) else { return }
        let nowBookmarked = !before.isBookmarked
        mutatePost(id: postID) { $0.isBookmarked = nowBookmarked }
        if nowBookmarked {
            var copy = findPost(id: postID) ?? before
            copy.isBookmarked = true
            savedPosts.removeAll { $0.id == copy.id }
            savedPosts.insert(copy, at: 0)
            if savedPosts.count > Self.maxSaved { savedPosts = Array(savedPosts.prefix(Self.maxSaved)) }
            showToast(activeAccount.map { "Saved to \($0.label)" } ?? "Saved to Library", isError: false)
        } else {
            savedPosts.removeAll { $0.id == postID }
            showToast("Removed from Saved", isError: false)
        }
        persistCollections()
        scheduleSyncToCounterpart(immediate: false)
        // Best-effort remote sync (X Free tier omits bookmark write scope).
        Task { try? await client.toggleBookmark(post: before, nowBookmarked: nowBookmarked, settings: settings) }
    }

    func removeSavedPost(at offsets: IndexSet) {
        let removedIDs = offsets.compactMap { savedPosts.indices.contains($0) ? savedPosts[$0].id : nil }
        Self.remove(offsets, from: &savedPosts)
        for id in removedIDs { mutatePost(id: id) { $0.isBookmarked = false } }
        persistCollections()
        scheduleSyncToCounterpart(immediate: false)
    }

    func toggleCommentLike(postID: String, commentID: String) {
        guard let existing = findPost(id: postID)?.comments.first(where: { $0.id == commentID }) else { return }
        let nowLiked = !existing.isLiked
        let newScore = max(0, existing.score + (nowLiked ? 1 : -1))
        mutatePost(id: postID) { p in
            if let idx = p.comments.firstIndex(where: { $0.id == commentID }) {
                p.comments[idx].isLiked = nowLiked
                p.comments[idx].score = newScore
            }
        }
        persistCollections()
    }

    func addComment(postID: String, text: String, replyToAuthor: String? = nil) async -> Bool {
        let trimmed = text.trimmed
        guard !trimmed.isEmpty, let targetPost = findPost(id: postID) else { return false }
        let replyTarget = replyToAuthor?.trimmed ?? ""
        let isNested = !replyTarget.isEmpty
        let finalText = (isNested && !trimmed.lowercased().hasPrefix(replyTarget.lowercased())) ? "\(replyTarget) \(trimmed)" : trimmed
        let commentAuthor: String = {
            if let handle = activeAccount?.handle.trimmed, !handle.isEmpty { return handle }
            return activeAccountDisplayName
        }()
        let comment = SocialComment(author: commentAuthor, handle: commentAuthor, text: finalText, depth: isNested ? 1 : 0)

        mutatePost(id: postID) { p in
            if isNested, let parentIdx = p.comments.firstIndex(where: {
                $0.handle.caseInsensitiveCompare(replyTarget) == .orderedSame ||
                $0.author.caseInsensitiveCompare(replyTarget) == .orderedSame
            }) {
                p.comments.insert(comment, at: parentIdx + 1)
            } else {
                p.comments.insert(comment, at: 0)
            }
            p.commentCount += 1
        }
        persistCollections()

        do {
            try await withTokenRefresh { current in
                try await client.sendReply(to: targetPost, text: finalText, settings: current)
            }
            return true
        } catch {
            mutatePost(id: postID) { p in
                p.comments.removeAll { $0.id == comment.id }
                p.commentCount = max(0, p.commentCount - 1)
            }
            persistCollections()
            showToast(error.localizedDescription, isError: true)
            return false
        }
    }

    // MARK: - Backup Export / Import (NEVER includes device-local searches!)

    func exportBackupJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let payload = SyncPayload(settings: settings, channels: channels, savedPosts: savedPosts, queuedPosts: queuedPosts, accounts: accounts, activeAccountID: activeAccountID)
        return (try? encoder.encode(payload)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    func importBackupJSON(_ raw: String) -> Bool {
        guard let data = raw.trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              ["settings", "channels", "accounts", "savedPosts", "queuedPosts"].contains(where: { obj[$0] != nil }) else {
            showToast("Invalid backup JSON", isError: true)
            return false
        }
        let iso = JSONDecoder()
        iso.dateDecodingStrategy = .iso8601
        guard let payload = (try? iso.decode(SyncPayload.self, from: data)) ?? (try? JSONDecoder().decode(SyncPayload.self, from: data)) else {
            showToast("Could not read backup JSON", isError: true)
            return false
        }
        applyPayload(payload, fromBackup: true)
        persistAndSync(immediate: true)
        showToast("Backup restored", isError: false)
        return true
    }

    func submitNewPost(text: String, destination: String) async -> Bool {
        let trimmed = text.trimmed
        guard !trimmed.isEmpty else { return false }
        do {
            try await withTokenRefresh { current in
                try await client.createPost(text: trimmed, destination: destination, settings: current)
            }
            let isMicro = AppBrand.isMicroblog
            let cleanDest = destination.trimmed
            let localPost = SocialPost(
                id: isMicro ? "local-\(UUID().uuidString)" : "lemmy_local_\(UUID().uuidString)",
                author: activeAccountDisplayName,
                handle: activeAccount?.handle ?? "",
                avatarInitials: activeAccount?.badgeInitial ?? String(AppBrand.platformName.prefix(1)).uppercased(),
                avatarColorHex: activeAccount?.colorHex ?? (isMicro ? "1d9bf0" : "ff4500"),
                community: isMicro ? nil : (cleanDest.isEmpty ? "c/technology" : cleanDest),
                title: isMicro ? nil : trimmed,
                body: isMicro ? trimmed : "",
                webURLString: AppBrand.primaryWebURLString,
                likeCount: 1,
                isLiked: true
            )
            posts.insert(localPost, at: 0)
            scheduleDiskCacheSave(posts)
            showToast("Posted as \(activeAccountDisplayName)", isError: false)
            return true
        } catch {
            showToast(error.localizedDescription, isError: true)
            return false
        }
    }

    // MARK: - Toast, Channels & Cache

    func showToast(_ message: String, isError: Bool) {
        toastDismissTask?.cancel()
        toastMessage = message
        toastIsError = isError
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: isError ? 5_000_000_000 : 3_000_000_000)
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    func dismissToast() {
        toastDismissTask?.cancel()
        toastMessage = nil
    }

    func addChannel(_ channel: FeedChannel) {
        guard !channels.contains(where: { $0.title.caseInsensitiveCompare(channel.title) == .orderedSame }) else { return }
        channels.append(channel)
        persistAndSync(immediate: true)
    }

    func deleteChannels(at offsets: IndexSet) {
        Self.remove(offsets, from: &channels)
        if channels.isEmpty { channels = AppBrand.defaultChannels }
        if !channels.contains(where: { $0.id == activeChannel.id }) { activeChannel = channels[0] }
        persistAndSync(immediate: true)
    }

    func clearMediaAndFeedCache() {
        WatchImageCache.shared.clearAll()
        for id in accounts.map(\.id) + [Self.defaultStorageBucketID] {
            if let url = Self.cacheURL(for: id) { try? FileManager.default.removeItem(at: url) }
        }
        showToast("Media cache cleared", isError: false)
    }

    func resetDefaults() {
        isSwitchingAccount = true
        for id in accounts.map(\.id) + [Self.defaultStorageBucketID] {
            if let url = Self.cacheURL(for: id) { try? FileManager.default.removeItem(at: url) }
        }
        settings = WatchQOLSettings()
        accounts = AppBrand.defaultAccounts
        activeAccountID = nil
        channels = AppBrand.defaultChannels
        activeChannel = channels[0]
        savedPosts = []
        queuedPosts = []
        readPostOrder = []
        readPostIDs = []
        localSearches = []
        postsReadToday = 0
        readTodayDate = Self.todayDateString()
        nextCursor = nil
        hasMorePages = false
        lastTestResult = nil
        posts = []
        isSwitchingAccount = false

        Self.saveJSON(localSearches, key: Self.accountKey("deviceOnly.searches", storageAccountID))
        Self.saveJSON(readPostOrder, key: Self.accountKey("read", storageAccountID))
        persistDailyReadCounter()
        persistCollections()
        recomputeVisiblePosts()
        persistAndSync(immediate: true)
    }

    // MARK: - Persistence Helpers

    func persistAndSync(immediate: Bool = false) {
        guard !isApplyingRemoteContext else { return }
        syncCredentialsBackToActiveAccountIfNeeded()
        persistCoreState()
        scheduleSyncToCounterpart(immediate: immediate)
    }

    private func persistCoreState() {
        Self.saveJSON(settings, key: Self.settingsKey)
        Self.saveJSON(accounts, key: Self.accountsKey)
        if let activeID = activeAccountID {
            UserDefaults.standard.set(activeID.uuidString, forKey: Self.activeAccountKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.activeAccountKey)
        }
        Self.saveJSON(channels, key: Self.channelsKey)
    }

    private func persistCollections() {
        scheduleDiskCacheSave(posts)
        Self.saveJSON(Array(savedPosts.prefix(Self.maxSaved)), key: Self.accountKey("saved", storageAccountID))
        Self.saveJSON(Array(queuedPosts.prefix(Self.maxQueue)), key: Self.accountKey("queue", storageAccountID))
    }

    private func applyAccountSnapshot(_ snapshot: AccountSnapshot) {
        savedPosts = snapshot.saved
        queuedPosts = snapshot.queued
        readPostOrder = snapshot.readOrder
        readPostIDs = Set(snapshot.readOrder)
        posts = snapshot.posts
        localSearches = snapshot.searches
        recomputeVisiblePosts()
        prefetchMedia(around: 0)
    }

    private func applyPayload(_ payload: SyncPayload, fromBackup: Bool) {
        if fromBackup { isSwitchingAccount = true } else { isApplyingRemoteContext = true }
        defer { if fromBackup { isSwitchingAccount = false } else { isApplyingRemoteContext = false } }

        let previousBucket = storageAccountID
        let previousToken = settings.apiToken
        if let rawIncoming = payload.accounts {
            let incomingAccounts = rawIncoming.filter { !Self.isLegacyPlaceholderAccount($0) }
            accounts = incomingAccounts
            if let incomingActive = payload.activeAccountID, accounts.contains(where: { $0.id == incomingActive }) {
                activeAccountID = incomingActive
            } else if let current = activeAccountID, accounts.contains(where: { $0.id == current }) {
                activeAccountID = current
            } else {
                activeAccountID = accounts.first?.id
            }
            if !fromBackup { localSearches = Self.loadLocalSearches(accountID: storageAccountID) }
            if storageAccountID != previousBucket {
                let order = Self.loadReadPostOrder(accountID: storageAccountID)
                readPostOrder = order
                readPostIDs = Set(order)
                if !fromBackup { posts = Self.loadDiskCache(for: storageAccountID) ?? [] }
            }
        }

        settings = payload.settings
        if let activeID = activeAccountID, let active = accounts.first(where: { $0.id == activeID }) {
            settings.apiToken = active.apiToken
            settings.refreshToken = active.refreshToken
            settings.accountDID = active.accountDID
            settings.instanceHost = active.instanceHost
            settings.customFeedURL = active.customFeedURL
        }
        if !payload.channels.isEmpty {
            channels = payload.channels
            if !channels.contains(where: { $0.id == activeChannel.id }) { activeChannel = channels[0] }
        }
        if let incomingQueued = payload.queuedPosts {
            queuedPosts = incomingQueued
        } else if !fromBackup && storageAccountID != previousBucket {
            queuedPosts = Self.loadJSON([SocialPost].self, key: Self.accountKey("queue", storageAccountID)) ?? []
        }
        if let incomingSaved = payload.savedPosts {
            savedPosts = incomingSaved
            let savedIds = Set(incomingSaved.map(\.id))
            for i in posts.indices { posts[i].isBookmarked = savedIds.contains(posts[i].id) }
            for i in queuedPosts.indices { queuedPosts[i].isBookmarked = savedIds.contains(queuedPosts[i].id) }
        } else if !fromBackup && storageAccountID != previousBucket {
            savedPosts = Self.loadJSON([SocialPost].self, key: Self.accountKey("saved", storageAccountID)) ?? []
        }
        if payload.savedPosts != nil || payload.queuedPosts != nil {
            Self.saveJSON(Array(savedPosts.prefix(Self.maxSaved)), key: Self.accountKey("saved", storageAccountID))
            Self.saveJSON(Array(queuedPosts.prefix(Self.maxQueue)), key: Self.accountKey("queue", storageAccountID))
        }
        recomputeVisiblePosts()
        persistCoreState()
        if !fromBackup {
            syncStatus = "Synced"
            // If iPhone just pushed a fresh real account login to Watch, automatically refresh the feed!
            if settings.apiToken != previousToken && !settings.apiToken.trimmed.isEmpty {
                Task { await self.refreshFeed() }
            }
        }
    }

    private func scheduleSyncToCounterpart(immediate: Bool) {
        syncDebounceTask?.cancel()
        if immediate {
            pushToCounterpart()
        } else {
            syncDebounceTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { return }
                self?.pushToCounterpart()
            }
        }
    }

    private struct AccountSnapshot {
        let saved, queued, posts: [SocialPost]
        let readOrder: [String]
        let searches: [DeviceSearchEntry]
    }

    private static func accountKey(_ bucket: String, _ id: UUID) -> String {
        "\(AppBrand.storagePrefix).\(bucket).\(id.uuidString)"
    }

    private static func loadAccountSnapshot(id: UUID) -> AccountSnapshot {
        AccountSnapshot(
            saved: loadJSON([SocialPost].self, key: accountKey("saved", id)) ?? [],
            queued: loadJSON([SocialPost].self, key: accountKey("queue", id)) ?? [],
            posts: loadDiskCache(for: id) ?? [],
            readOrder: loadReadPostOrder(accountID: id),
            searches: loadLocalSearches(accountID: id)
        )
    }

    private static func loadLocalSearches(accountID: UUID) -> [DeviceSearchEntry] {
        loadJSON([DeviceSearchEntry].self, key: accountKey("deviceOnly.searches", accountID)) ?? []
    }

    private static func loadReadPostOrder(accountID: UUID) -> [String] {
        guard let raw = loadJSON([String].self, key: accountKey("read", accountID)) else { return [] }
        var seen = Set<String>()
        return Array(raw.filter { seen.insert($0).inserted }.suffix(maxReadHistory))
    }

    private static func loadJSON<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func saveJSON<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }

    private static func remove<T>(_ offsets: IndexSet, from list: inout [T]) {
        for idx in offsets.sorted(by: >) where list.indices.contains(idx) { list.remove(at: idx) }
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static func todayDateString() -> String { dayFormatter.string(from: Date()) }

    private func scheduleDiskCacheSave(_ items: [SocialPost]) {
        let snapshot = Array(items.prefix(35))
        let url = Self.cacheURL(for: storageAccountID)
        diskSaveTask?.cancel()
        diskSaveTask = Task.detached(priority: .utility) {
            guard !Task.isCancelled, let url, let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    private static func loadDiskCache(for id: UUID) -> [SocialPost]? {
        guard let url = cacheURL(for: id),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([SocialPost].self, from: data),
              !decoded.isEmpty else { return nil }
        return decoded
    }

    nonisolated private static func cacheURL(for id: UUID) -> URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("\(AppBrand.storagePrefix).feedcache.\(id.uuidString).json")
    }

    // MARK: - WatchConnectivity (Deliberately EXCLUDES device-local searches!)

    func activateConnectivityIfNeeded() {
        guard !sessionActivated, WCSession.isSupported() else { return }
        sessionActivated = true
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func pushToCounterpart() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            hasPendingSync = true
            activateConnectivityIfNeeded()
            return
        }
        hasPendingSync = false
        guard let data = buildWatchSafePayloadData() else { return }
        do {
            try session.updateApplicationContext([Self.contextKey: data])
            syncStatus = "Synced"
        } catch {
            syncStatus = "Sync pending"
        }
    }

    private func buildWatchSafePayloadData() -> Data? {
        let encoder = JSONEncoder()
        let maxBytes = 55_000

        func slim(_ source: [SocialPost], limit: Int, comments: Int, bodyLimit: Int?, trimGallery: Bool) -> [SocialPost]? {
            guard limit > 0 else { return nil }
            return source.prefix(limit).map { post in
                var s = post
                s.comments = comments > 0 ? Array(post.comments.prefix(comments)) : []
                if let bodyLimit, s.body.count > bodyLimit { s.body = String(s.body.prefix(bodyLimit)) }
                if trimGallery && s.mediaGalleryURLStrings.count > 1 { s.mediaGalleryURLStrings = Array(s.mediaGalleryURLStrings.prefix(1)) }
                return s
            }
        }

        // Progressive compaction prevents updateApplicationContext from hitting WCErrorCodePayloadTooLarge (64 KB).
        let tiers: [(saved: Int, queued: Int, sc: Int, qc: Int, body: Int?, trim: Bool)] = [
            (15, 10, 3, 2, nil, false),
            (12, 10, 0, 0, 600, false),
            (8, 8, 0, 0, 320, true),
            (4, 4, 0, 0, 180, true),
            (0, 0, 0, 0, nil, true)
        ]
        for t in tiers {
            let payload = SyncPayload(
                settings: settings,
                channels: channels,
                savedPosts: slim(savedPosts, limit: t.saved, comments: t.sc, bodyLimit: t.body, trimGallery: t.trim),
                queuedPosts: slim(queuedPosts, limit: t.queued, comments: t.qc, bodyLimit: t.body, trimGallery: t.trim),
                accounts: accounts,
                activeAccountID: activeAccountID
            )
            if let data = try? encoder.encode(payload), data.count <= maxBytes { return data }
        }
        return nil
    }
}

extension AppStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let existing = session.receivedApplicationContext
        Task { @MainActor in
            guard activationState == .activated else { return }
            self.syncStatus = "Ready"
            if let data = existing[Self.contextKey] as? Data, let payload = try? JSONDecoder().decode(SyncPayload.self, from: data) {
                self.applyPayload(payload, fromBackup: false)
            }
            if self.hasPendingSync { self.pushToCounterpart() }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext[Self.contextKey] as? Data,
              let payload = try? JSONDecoder().decode(SyncPayload.self, from: data) else { return }
        Task { @MainActor in self.applyPayload(payload, fromBackup: false) }
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
}
