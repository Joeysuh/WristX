import Combine
import Foundation
import WatchConnectivity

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
    @Published var activeAccountID: UUID
    @Published var channels: [FeedChannel]
    @Published var activeChannel: FeedChannel
    @Published var posts: [SocialPost] {
        didSet {
            recomputeVisiblePosts()
        }
    }
    @Published private(set) var visiblePosts: [SocialPost] = []
    @Published var savedPosts: [SocialPost]
    /// Offline Read Later / Watch Queue, synced cleanly to counterpart (capped for WatchConnectivity safety).
    @Published var queuedPosts: [SocialPost]
    /// Per-account read tracking, persisted locally and capped to 300 IDs.
    @Published private(set) var readPostIDs: Set<String>
    /// Daily read counter persisted with yyyy-MM-dd date string, auto-resets each day.
    @Published private(set) var postsReadToday: Int
    /// Strictly device-local & account-local search history. NEVER sent over WatchConnectivity!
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

    private let settingsKey = "\(AppBrand.storagePrefix).settings"
    private let accountsKey = "\(AppBrand.storagePrefix).accounts"
    private let activeAccountKey = "\(AppBrand.storagePrefix).activeAccountID"
    private let channelsKey = "\(AppBrand.storagePrefix).channels"
    private let savedKey = "\(AppBrand.storagePrefix).saved"
    private let readTodayCountKey = "\(AppBrand.storagePrefix).stats.readTodayCount"
    private let readTodayDateKey = "\(AppBrand.storagePrefix).stats.readTodayDate"
    private let contextKey = "sync_payload_v2"

    var unreadCount: Int { posts.filter { !readPostIDs.contains($0.id) }.count }

    var activeAccount: AccountProfile {
        accounts.first(where: { $0.id == activeAccountID }) ?? accounts[0]
    }

    /// True if the active account isolates its Live Web session (Alt / Guest / Private) or user disabled Stay Signed In.
    var shouldUseEphemeralWebSession: Bool {
        activeAccount.ephemeralWebSession || !settings.staySignedInWeb
    }

    override init() {
        let defaults = UserDefaults.standard

        var loadedSettings: WatchQOLSettings
        if let data = defaults.data(forKey: "\(AppBrand.storagePrefix).settings"),
           let decoded = try? JSONDecoder().decode(WatchQOLSettings.self, from: data) {
            loadedSettings = decoded
        } else {
            loadedSettings = WatchQOLSettings()
        }

        var loadedAccounts: [AccountProfile]
        if let data = defaults.data(forKey: "\(AppBrand.storagePrefix).accounts"),
           let decoded = try? JSONDecoder().decode([AccountProfile].self, from: data),
           !decoded.isEmpty {
            loadedAccounts = decoded
        } else {
            loadedAccounts = AppBrand.defaultAccounts
            // Seamless v2.1 -> v2.2 migration of any existing token/feed URL into Main account
            loadedAccounts[0].apiToken = loadedSettings.apiToken
            loadedAccounts[0].customFeedURL = loadedSettings.customFeedURL
        }

        let resolvedActiveID: UUID
        if let rawID = defaults.string(forKey: "\(AppBrand.storagePrefix).activeAccountID"),
           let uuid = UUID(uuidString: rawID),
           loadedAccounts.contains(where: { $0.id == uuid }) {
            resolvedActiveID = uuid
        } else {
            resolvedActiveID = loadedAccounts[0].id
        }

        if let currentAcc = loadedAccounts.first(where: { $0.id == resolvedActiveID }) {
            loadedSettings.apiToken = currentAcc.apiToken
            loadedSettings.customFeedURL = currentAcc.customFeedURL
        }

        let loadedChannels: [FeedChannel]
        if let data = defaults.data(forKey: "\(AppBrand.storagePrefix).channels"),
           let decoded = try? JSONDecoder().decode([FeedChannel].self, from: data),
           !decoded.isEmpty {
            loadedChannels = decoded
        } else {
            loadedChannels = AppBrand.defaultChannels
        }

        let loadedSaved = Self.loadSavedPosts(accountID: resolvedActiveID, fallbackKey: "\(AppBrand.storagePrefix).saved")
        let loadedQueued = Self.loadQueuedPosts(accountID: resolvedActiveID)
        let loadedReadOrder = Self.loadReadPostOrder(accountID: resolvedActiveID)
        let today = Self.todayDateString()
        let storedDate = defaults.string(forKey: "\(AppBrand.storagePrefix).stats.readTodayDate")
        let loadedReadToday: Int
        if storedDate == today {
            loadedReadToday = max(0, defaults.integer(forKey: "\(AppBrand.storagePrefix).stats.readTodayCount"))
        } else {
            loadedReadToday = 0
            defaults.set(today, forKey: "\(AppBrand.storagePrefix).stats.readTodayDate")
            defaults.set(0, forKey: "\(AppBrand.storagePrefix).stats.readTodayCount")
        }
        let loadedCache = Self.loadDiskCache(filename: Self.cacheFilename(for: resolvedActiveID))
            ?? Self.loadDiskCache(filename: "\(AppBrand.storagePrefix).feedcache.json")
            ?? AppBrand.previewPosts
        let loadedSearches = Self.loadLocalSearches(accountID: resolvedActiveID)

        self.settings = loadedSettings
        self.accounts = loadedAccounts
        self.activeAccountID = resolvedActiveID
        self.channels = loadedChannels
        self.activeChannel = loadedChannels[0]
        self.savedPosts = loadedSaved
        self.queuedPosts = loadedQueued
        self.readPostOrder = loadedReadOrder
        self.readPostIDs = Set(loadedReadOrder)
        self.readTodayDate = today
        self.postsReadToday = loadedReadToday
        self.posts = loadedCache
        self.localSearches = loadedSearches
        super.init()
        self.recomputeVisiblePosts()
        self.prefetchMedia(around: 0)
    }

    private func recomputeVisiblePosts() {
        let keywords = settings.mutedKeywords
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        visiblePosts = posts.filter { post in
            if settings.mediaOnly && !post.hasMedia { return false }
            if settings.hideReposts && post.isRepostItem { return false }
            if settings.hideReadPosts && readPostIDs.contains(post.id) { return false }
            if !keywords.isEmpty {
                let haystack = "\(post.title ?? "") \(post.body) \(post.author) \(post.handle) \(post.community ?? "")".lowercased()
                if keywords.contains(where: { haystack.contains($0) }) { return false }
            }
            return true
        }
    }

    private func syncCredentialsBackToActiveAccountIfNeeded() {
        guard !isSwitchingAccount, !isApplyingRemoteContext else { return }
        if let idx = accounts.firstIndex(where: { $0.id == activeAccountID }) {
            if accounts[idx].apiToken != settings.apiToken || accounts[idx].customFeedURL != settings.customFeedURL {
                accounts[idx].apiToken = settings.apiToken
                accounts[idx].customFeedURL = settings.customFeedURL
            }
        }
    }

    // MARK: - Multi-Account Switching

    func switchAccount(to id: UUID) {
        guard let target = accounts.first(where: { $0.id == id }), target.id != activeAccountID else { return }
        isSwitchingAccount = true
        defer { isSwitchingAccount = false }

        activeAccountID = target.id
        settings.apiToken = target.apiToken
        settings.customFeedURL = target.customFeedURL
        nextCursor = nil
        hasMorePages = false
        lastTestResult = nil

        // Swap per-account offline cache, bookmarks, read queue, read history, and strictly device-local search history
        savedPosts = Self.loadSavedPosts(accountID: target.id, fallbackKey: nil)
        queuedPosts = Self.loadQueuedPosts(accountID: target.id)
        readPostOrder = Self.loadReadPostOrder(accountID: target.id)
        readPostIDs = Set(readPostOrder)
        posts = Self.loadDiskCache(filename: Self.cacheFilename(for: target.id)) ?? AppBrand.previewPosts
        localSearches = Self.loadLocalSearches(accountID: target.id)
        recomputeVisiblePosts()
        prefetchMedia(around: 0)

        persistAndSync(immediate: true)
        showToast("Switched to \(target.label) (\(target.modeLabel))", isError: false)
    }

    func addAccount(
        label: String,
        handle: String,
        colorHex: String,
        apiToken: String = "",
        customFeedURL: String = "",
        ephemeralWebSession: Bool = true
    ) {
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanLabel.isEmpty else { return }
        let defaultHandle = AppBrand.platformName == "X"
            ? "@\(cleanLabel.lowercased().replacingOccurrences(of: " ", with: ""))"
            : "u/\(cleanLabel.lowercased().replacingOccurrences(of: " ", with: ""))"
        let cleanHandle = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = AccountProfile(
            label: cleanLabel,
            handle: cleanHandle.isEmpty ? defaultHandle : cleanHandle,
            colorHex: colorHex,
            apiToken: apiToken.trimmingCharacters(in: .whitespacesAndNewlines),
            customFeedURL: customFeedURL.trimmingCharacters(in: .whitespacesAndNewlines),
            ephemeralWebSession: ephemeralWebSession
        )
        accounts.append(profile)
        switchAccount(to: profile.id)
    }

    func updateActiveAccount(label: String, handle: String, colorHex: String, ephemeralWebSession: Bool) {
        guard let idx = accounts.firstIndex(where: { $0.id == activeAccountID }) else { return }
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanLabel.isEmpty { accounts[idx].label = cleanLabel }
        let cleanHandle = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanHandle.isEmpty { accounts[idx].handle = cleanHandle }
        accounts[idx].colorHex = colorHex
        accounts[idx].ephemeralWebSession = ephemeralWebSession
        persistAndSync(immediate: true)
    }

    func deleteAccount(id: UUID) {
        guard accounts.count > 1 else { return }
        let wasActive = (id == activeAccountID)
        accounts.removeAll { $0.id == id }
        // Clean up deleted account's device-local searches, saved posts, queue, and read history
        UserDefaults.standard.removeObject(forKey: Self.localSearchKey(for: id))
        UserDefaults.standard.removeObject(forKey: Self.savedKey(for: id))
        UserDefaults.standard.removeObject(forKey: Self.queueKey(for: id))
        UserDefaults.standard.removeObject(forKey: Self.readKey(for: id))
        if let url = Self.cacheURL(filename: Self.cacheFilename(for: id)) {
            try? FileManager.default.removeItem(at: url)
        }
        if wasActive, let first = accounts.first {
            switchAccount(to: first.id)
        } else {
            persistAndSync(immediate: true)
        }
    }

    func searchHistoryCount(for accountID: UUID) -> Int {
        if accountID == activeAccountID {
            return localSearches.count
        }
        return Self.loadLocalSearches(accountID: accountID).count
    }

    func savedCount(for accountID: UUID) -> Int {
        if accountID == activeAccountID {
            return savedPosts.count
        }
        return Self.loadSavedPosts(accountID: accountID, fallbackKey: nil).count
    }

    // MARK: - Device-Isolated Search (NEVER synced between Watch & iPhone)

    func recordLocalSearch(_ rawQuery: String) {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        localSearches.removeAll { $0.query.caseInsensitiveCompare(trimmed) == .orderedSame }
        localSearches.insert(DeviceSearchEntry(query: trimmed), at: 0)
        if localSearches.count > 25 {
            localSearches = Array(localSearches.prefix(25))
        }
        persistLocalSearches()
    }

    func removeLocalSearch(at offsets: IndexSet) {
        for idx in offsets.sorted(by: >) where localSearches.indices.contains(idx) {
            localSearches.remove(at: idx)
        }
        persistLocalSearches()
    }

    func clearLocalSearches() {
        localSearches = []
        persistLocalSearches()
        showToast("Cleared device search history", isError: false)
    }

    func searchCachedPosts(query: String) -> [SocialPost] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return [] }
        var seen = Set<String>()
        var combined: [SocialPost] = []
        for post in posts + savedPosts + queuedPosts {
            guard seen.insert(post.id).inserted else { continue }
            let haystack = "\(post.title ?? "") \(post.body) \(post.author) \(post.handle) \(post.community ?? "")".lowercased()
            if haystack.contains(needle) {
                combined.append(post)
            }
        }
        return combined
    }

    func runLiveNativeSearch(query: String) async -> [SocialPost] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        recordLocalSearch(trimmed)
        guard settings.hasLiveNativeSource else {
            return searchCachedPosts(query: trimmed)
        }
        do {
            let results = try await client.searchPosts(query: trimmed, settings: settings)
            return results.isEmpty ? searchCachedPosts(query: trimmed) : results
        } catch {
            showToast(error.localizedDescription, isError: true)
            return searchCachedPosts(query: trimmed)
        }
    }

    private func persistLocalSearches() {
        let key = Self.localSearchKey(for: activeAccountID)
        if let data = try? JSONEncoder().encode(localSearches) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func localSearchKey(for accountID: UUID) -> String {
        "\(AppBrand.storagePrefix).deviceOnly.searches.\(accountID.uuidString)"
    }

    private static func loadLocalSearches(accountID: UUID) -> [DeviceSearchEntry] {
        guard let data = UserDefaults.standard.data(forKey: localSearchKey(for: accountID)),
              let decoded = try? JSONDecoder().decode([DeviceSearchEntry].self, from: data) else {
            return []
        }
        return decoded
    }

    // MARK: - Read Tracking & Daily Stats

    func isRead(_ postID: String) -> Bool {
        readPostIDs.contains(postID)
    }

    func markAsRead(postID: String) {
        ensureDailyCounterCurrent()
        guard !readPostIDs.contains(postID) else { return }
        readPostIDs.insert(postID)
        readPostOrder.append(postID)
        trimReadHistoryIfNeeded()
        postsReadToday += 1
        persistReadPostIDs()
        persistDailyReadCounter()
        if settings.hideReadPosts {
            recomputeVisiblePosts()
        }
    }

    func markAllRead() {
        ensureDailyCounterCurrent()
        var newlyReadCount = 0
        for post in posts {
            if readPostIDs.insert(post.id).inserted {
                readPostOrder.append(post.id)
                newlyReadCount += 1
            }
        }
        trimReadHistoryIfNeeded()
        if newlyReadCount > 0 {
            postsReadToday += newlyReadCount
            persistReadPostIDs()
            persistDailyReadCounter()
        }
        if settings.hideReadPosts {
            recomputeVisiblePosts()
        }
        showToast(newlyReadCount > 0 ? "Marked \(newlyReadCount) posts read" : "All posts already read", isError: false)
    }

    func clearReadHistory() {
        readPostOrder = []
        readPostIDs = []
        persistReadPostIDs()
        recomputeVisiblePosts()
        showToast("Cleared read history", isError: false)
    }

    private func trimReadHistoryIfNeeded() {
        let maxReadHistory = 300
        if readPostOrder.count > maxReadHistory {
            let overflow = readPostOrder.count - maxReadHistory
            let evicted = readPostOrder.prefix(overflow)
            readPostOrder.removeFirst(overflow)
            for id in evicted {
                readPostIDs.remove(id)
            }
        }
    }

    private func ensureDailyCounterCurrent() {
        let today = Self.todayDateString()
        if readTodayDate != today {
            readTodayDate = today
            postsReadToday = 0
            persistDailyReadCounter()
        }
    }

    private func persistDailyReadCounter() {
        let defaults = UserDefaults.standard
        defaults.set(readTodayDate, forKey: readTodayDateKey)
        defaults.set(postsReadToday, forKey: readTodayCountKey)
    }

    // MARK: - Offline Read Later / Watch Queue

    func isQueued(_ postID: String) -> Bool {
        queuedPosts.contains(where: { $0.id == postID })
    }

    func toggleQueue(postID: String) {
        if isQueued(postID) {
            queuedPosts.removeAll { $0.id == postID }
            showToast("Removed from Queue", isError: false)
        } else {
            guard let post = findPost(id: postID) else { return }
            queuedPosts.insert(post, at: 0)
            if queuedPosts.count > 25 {
                queuedPosts = Array(queuedPosts.prefix(25))
            }
            if !post.allImageURLs.isEmpty {
                WatchImageCache.shared.prefetch(
                    urls: Array(post.allImageURLs.prefix(2)),
                    maxPixelSize: settings.mediaQuality.cardImageMaxPixels
                )
            }
            showToast("Added to Read Queue", isError: false)
        }
        persistQueued()
        scheduleSyncToCounterpart(immediate: false)
    }

    func removeQueuedPost(at offsets: IndexSet) {
        for idx in offsets.sorted(by: >) where queuedPosts.indices.contains(idx) {
            queuedPosts.remove(at: idx)
        }
        persistQueued()
        scheduleSyncToCounterpart(immediate: false)
    }

    // MARK: - Feed & Pagination

    func refreshFeed(channel: FeedChannel? = nil) async {
        if let channel {
            activeChannel = channel
        }
        isLoading = true
        nextCursor = nil
        hasMorePages = false
        defer { isLoading = false }

        do {
            let page = try await client.fetchFeed(channel: activeChannel, settings: settings, cursor: nil)
            let savedIds = Set(savedPosts.map(\.id))
            let merged = page.posts.map { item -> SocialPost in
                var copy = item
                if savedIds.contains(copy.id) { copy.isBookmarked = true }
                return copy
            }
            posts = merged
            nextCursor = page.nextCursor
            hasMorePages = (page.nextCursor != nil)
            scheduleDiskCacheSave(merged)
            prefetchMedia(around: 0)

            if !settings.hasLiveNativeSource {
                showToast("Preview - Tap Live Web in Menu for free live \(AppBrand.platformName)", isError: false)
            } else {
                showToast("Updated \(merged.count) posts", isError: false)
            }
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func loadMoreIfNeeded() async {
        guard !isLoading, !isLoadingMore, let cursor = nextCursor, !cursor.isEmpty else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }

        do {
            let page = try await client.fetchFeed(channel: activeChannel, settings: settings, cursor: cursor)
            let existingIds = Set(posts.map(\.id))
            let savedIds = Set(savedPosts.map(\.id))
            let fresh = page.posts.compactMap { item -> SocialPost? in
                guard !existingIds.contains(item.id) else { return nil }
                var copy = item
                if savedIds.contains(copy.id) { copy.isBookmarked = true }
                return copy
            }
            posts.append(contentsOf: fresh)
            nextCursor = page.nextCursor
            hasMorePages = (page.nextCursor != nil)
            scheduleDiskCacheSave(posts)
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func loadComments(for postID: String) async {
        guard settings.hasLiveNativeSource else { return }
        guard let target = findPost(id: postID) else { return }
        loadingCommentsForPostID = postID
        defer {
            if loadingCommentsForPostID == postID {
                loadingCommentsForPostID = nil
            }
        }

        do {
            let loaded = try await client.fetchComments(for: target, settings: settings)
            guard !loaded.isEmpty else { return }
            mutatePost(id: postID) { p in
                let loadedIds = Set(loaded.map(\.id))
                let localOnly = p.comments.filter { !loadedIds.contains($0.id) && $0.relativeTime == "now" }
                p.comments = localOnly + loaded
            }
            scheduleDiskCacheSave(posts)
            persistSaved()
            persistQueued()
        } catch {
            // Keep cached comments silently
        }
    }

    func prefetchMedia(around index: Int) {
        let items = visiblePosts
        guard !items.isEmpty else { return }
        let upper = min(items.count - 1, index + 2)
        let lower = max(0, index)
        guard lower <= upper else { return }
        var urls: [URL] = []
        for idx in lower...upper {
            urls.append(contentsOf: items[idx].allImageURLs.prefix(2))
        }
        WatchImageCache.shared.prefetch(urls: urls, maxPixelSize: settings.mediaQuality.cardImageMaxPixels)
    }

    func testAPIConnection() async {
        isTestingConnection = true
        defer { isTestingConnection = false }
        lastTestResult = await client.testConnection(settings: settings)
    }

    // MARK: - Post Actions (Synced across Feed + Saved + Read Queue, with full rollback)

    func findPost(id: String) -> SocialPost? {
        posts.first(where: { $0.id == id })
            ?? savedPosts.first(where: { $0.id == id })
            ?? queuedPosts.first(where: { $0.id == id })
    }

    private func mutatePost(id: String, _ mutation: (inout SocialPost) -> Void) {
        if let idx = posts.firstIndex(where: { $0.id == id }) {
            mutation(&posts[idx])
        }
        if let sIdx = savedPosts.firstIndex(where: { $0.id == id }) {
            mutation(&savedPosts[sIdx])
        }
        if let qIdx = queuedPosts.firstIndex(where: { $0.id == id }) {
            mutation(&queuedPosts[qIdx])
        }
    }

    func toggleLike(postID: String) {
        guard let before = findPost(id: postID) else { return }
        let wasLiked = before.isLiked
        let wasDownvoted = before.isDownvoted
        let previousCount = before.likeCount

        mutatePost(id: postID) { p in
            p.isLiked.toggle()
            if p.isLiked {
                p.likeCount += wasDownvoted ? 2 : 1
                p.isDownvoted = false
            } else {
                p.likeCount = max(0, p.likeCount - 1)
            }
        }
        guard let updatedPost = findPost(id: postID) else { return }
        scheduleDiskCacheSave(posts)
        persistSaved()
        persistQueued()

        Task {
            do {
                try await client.toggleLike(post: updatedPost, nowLiked: updatedPost.isLiked, settings: settings)
            } catch {
                mutatePost(id: postID) { p in
                    p.isLiked = wasLiked
                    p.isDownvoted = wasDownvoted
                    p.likeCount = previousCount
                }
                scheduleDiskCacheSave(posts)
                persistSaved()
                persistQueued()
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func toggleDownvote(postID: String) {
        guard let before = findPost(id: postID) else { return }
        let wasLiked = before.isLiked
        let wasDownvoted = before.isDownvoted
        let previousCount = before.likeCount

        mutatePost(id: postID) { p in
            p.isDownvoted.toggle()
            if p.isDownvoted {
                p.likeCount -= wasLiked ? 2 : 1
                p.isLiked = false
            } else {
                p.likeCount += 1
            }
        }
        guard let updatedPost = findPost(id: postID) else { return }
        scheduleDiskCacheSave(posts)
        persistSaved()
        persistQueued()

        Task {
            do {
                try await client.toggleDownvote(post: updatedPost, nowDownvoted: updatedPost.isDownvoted, settings: settings)
            } catch {
                mutatePost(id: postID) { p in
                    p.isLiked = wasLiked
                    p.isDownvoted = wasDownvoted
                    p.likeCount = previousCount
                }
                scheduleDiskCacheSave(posts)
                persistSaved()
                persistQueued()
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func toggleRepost(postID: String) {
        guard AppBrand.platformName == "X", let before = findPost(id: postID) else { return }
        let wasReposted = before.isReposted
        let previousCount = before.repostCount

        mutatePost(id: postID) { p in
            p.isReposted.toggle()
            p.repostCount = max(0, p.repostCount + (p.isReposted ? 1 : -1))
        }
        guard let updated = findPost(id: postID) else { return }
        scheduleDiskCacheSave(posts)
        persistSaved()
        persistQueued()

        Task {
            do {
                try await client.toggleRepost(post: updated, nowReposted: updated.isReposted, settings: settings)
            } catch {
                mutatePost(id: postID) { p in
                    p.isReposted = wasReposted
                    p.repostCount = previousCount
                }
                scheduleDiskCacheSave(posts)
                persistSaved()
                persistQueued()
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    func toggleBookmark(postID: String) {
        guard let before = findPost(id: postID) else { return }
        let nowBookmarked = !before.isBookmarked

        if let idx = posts.firstIndex(where: { $0.id == postID }) {
            posts[idx].isBookmarked = nowBookmarked
        }
        if let qIdx = queuedPosts.firstIndex(where: { $0.id == postID }) {
            queuedPosts[qIdx].isBookmarked = nowBookmarked
        }

        if nowBookmarked {
            var copy = findPost(id: postID) ?? before
            copy.isBookmarked = true
            savedPosts.removeAll { $0.id == copy.id }
            savedPosts.insert(copy, at: 0)
            showToast("Saved to \(activeAccount.label)", isError: false)
        } else {
            savedPosts.removeAll { $0.id == postID }
            showToast("Removed from Saved", isError: false)
        }

        persistSaved()
        persistQueued()
        scheduleDiskCacheSave(posts)
        scheduleSyncToCounterpart(immediate: false)

        Task {
            try? await client.toggleBookmark(post: before, nowBookmarked: nowBookmarked, settings: settings)
        }
    }

    func removeSavedPost(at offsets: IndexSet) {
        let removedIDs = offsets.compactMap { savedPosts.indices.contains($0) ? savedPosts[$0].id : nil }
        for idx in offsets.sorted(by: >) where savedPosts.indices.contains(idx) {
            savedPosts.remove(at: idx)
        }
        for id in removedIDs {
            if let idx = posts.firstIndex(where: { $0.id == id }) {
                posts[idx].isBookmarked = false
            }
            if let qIdx = queuedPosts.firstIndex(where: { $0.id == id }) {
                queuedPosts[qIdx].isBookmarked = false
            }
        }
        persistSaved()
        persistQueued()
        scheduleDiskCacheSave(posts)
        scheduleSyncToCounterpart(immediate: false)
    }

    func toggleCommentLike(postID: String, commentID: String) {
        guard let post = findPost(id: postID),
              let existing = post.comments.first(where: { $0.id == commentID }) else { return }
        let nowLiked = !existing.isLiked
        let newScore = max(0, existing.score + (nowLiked ? 1 : -1))
        mutatePost(id: postID) { p in
            if let cIdx = p.comments.firstIndex(where: { $0.id == commentID }) {
                p.comments[cIdx].isLiked = nowLiked
                p.comments[cIdx].score = newScore
            }
        }
        scheduleDiskCacheSave(posts)
        persistSaved()
        persistQueued()
    }

    func addComment(postID: String, text: String, replyToAuthor: String? = nil) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let targetPost = findPost(id: postID) else { return false }

        let replyTarget = replyToAuthor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isNestedReply = !replyTarget.isEmpty
        let finalText: String
        if isNestedReply {
            if trimmed.lowercased().hasPrefix(replyTarget.lowercased()) {
                finalText = trimmed
            } else {
                finalText = "\(replyTarget) \(trimmed)"
            }
        } else {
            finalText = trimmed
        }

        let comment = SocialComment(
            author: activeAccount.handle,
            handle: activeAccount.handle,
            text: finalText,
            relativeTime: "now",
            score: 1,
            depth: isNestedReply ? 1 : 0
        )
        mutatePost(id: postID) { p in
            if isNestedReply,
               let parentIdx = p.comments.firstIndex(where: {
                   $0.handle.caseInsensitiveCompare(replyTarget) == .orderedSame ||
                   $0.author.caseInsensitiveCompare(replyTarget) == .orderedSame
               }) {
                p.comments.insert(comment, at: parentIdx + 1)
            } else {
                p.comments.insert(comment, at: 0)
            }
            p.commentCount += 1
        }
        scheduleDiskCacheSave(posts)
        persistSaved()
        persistQueued()

        do {
            try await client.sendReply(to: targetPost, text: finalText, settings: settings)
            return true
        } catch {
            mutatePost(id: postID) { p in
                p.comments.removeAll { $0.id == comment.id }
                p.commentCount = max(0, p.commentCount - 1)
            }
            scheduleDiskCacheSave(posts)
            persistSaved()
            persistQueued()
            showToast(error.localizedDescription, isError: true)
            return false
        }
    }

    // MARK: - Backup Export / Import (NEVER includes device-local searches!)

    func exportBackupJSON() -> String {
        let payload = SyncPayload(
            settings: settings,
            channels: channels,
            savedPosts: savedPosts,
            queuedPosts: queuedPosts,
            accounts: accounts,
            activeAccountID: activeAccountID,
            updatedAt: Date()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(payload),
              let json = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return json
    }

    func importBackupJSON(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8) else {
            showToast("Invalid backup JSON", isError: true)
            return false
        }
        guard let jsonObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              jsonObj["settings"] != nil ||
              jsonObj["channels"] != nil ||
              jsonObj["accounts"] != nil ||
              jsonObj["savedPosts"] != nil ||
              jsonObj["queuedPosts"] != nil else {
            showToast("Invalid backup JSON", isError: true)
            return false
        }

        let isoDecoder = JSONDecoder()
        isoDecoder.dateDecodingStrategy = .iso8601
        let decodedPayload: SyncPayload?
        if let isoDecoded = try? isoDecoder.decode(SyncPayload.self, from: data) {
            decodedPayload = isoDecoded
        } else {
            decodedPayload = try? JSONDecoder().decode(SyncPayload.self, from: data)
        }
        guard let payload = decodedPayload else {
            showToast("Could not read backup JSON", isError: true)
            return false
        }

        isSwitchingAccount = true
        defer { isSwitchingAccount = false }

        let previousActiveID = activeAccountID
        if let incomingAccounts = payload.accounts, !incomingAccounts.isEmpty {
            accounts = incomingAccounts
            if let incomingActive = payload.activeAccountID,
               accounts.contains(where: { $0.id == incomingActive }) {
                activeAccountID = incomingActive
            } else if !accounts.contains(where: { $0.id == activeAccountID }) {
                activeAccountID = accounts[0].id
            }
            if activeAccountID != previousActiveID {
                readPostOrder = Self.loadReadPostOrder(accountID: activeAccountID)
                readPostIDs = Set(readPostOrder)
            }
        }

        settings = payload.settings
        if let incomingAccounts = payload.accounts, !incomingAccounts.isEmpty,
           let active = accounts.first(where: { $0.id == activeAccountID }) {
            settings.apiToken = active.apiToken
            settings.customFeedURL = active.customFeedURL
        }

        if !payload.channels.isEmpty {
            channels = payload.channels
            if !channels.contains(where: { $0.id == activeChannel.id }) {
                activeChannel = channels[0]
            }
        }

        if let incomingSaved = payload.savedPosts {
            savedPosts = incomingSaved
            let savedIds = Set(incomingSaved.map(\.id))
            for idx in posts.indices {
                posts[idx].isBookmarked = savedIds.contains(posts[idx].id)
            }
            persistSaved()
        }

        if let incomingQueued = payload.queuedPosts {
            queuedPosts = incomingQueued
            let savedIds = Set(savedPosts.map(\.id))
            for idx in queuedPosts.indices {
                queuedPosts[idx].isBookmarked = savedIds.contains(queuedPosts[idx].id)
            }
            persistQueued()
        }

        isSwitchingAccount = false
        recomputeVisiblePosts()
        persistAndSync(immediate: true)
        showToast("Backup restored", isError: false)
        return true
    }

    func submitNewPost(text: String, destination: String) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        do {
            try await client.createPost(text: trimmed, destination: destination, settings: settings)
            let isX = AppBrand.platformName == "X"
            let cleanDest = destination.trimmingCharacters(in: .whitespacesAndNewlines)
            let localPost = SocialPost(
                id: isX ? "local-\(UUID().uuidString)" : "t3_local_\(UUID().uuidString)",
                author: activeAccount.label,
                handle: activeAccount.handle,
                isVerified: false,
                avatarInitials: activeAccount.badgeInitial,
                avatarColorHex: activeAccount.colorHex,
                community: isX ? nil : (cleanDest.isEmpty ? "r/reddit" : cleanDest),
                relativeTime: "now",
                title: isX ? nil : trimmed,
                body: isX ? trimmed : "",
                imageURLString: nil,
                videoURLString: nil,
                videoDurationLabel: nil,
                webURLString: AppBrand.primaryWebURLString,
                likeCount: 1,
                commentCount: 0,
                repostCount: 0,
                isLiked: true,
                isDownvoted: false,
                isReposted: false,
                isBookmarked: false,
                isRepostItem: false,
                comments: []
            )
            posts.insert(localPost, at: 0)
            scheduleDiskCacheSave(posts)
            showToast("Posted as \(activeAccount.label)", isError: false)
            return true
        } catch {
            showToast(error.localizedDescription, isError: true)
            return false
        }
    }

    // MARK: - Toast Notifications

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

    // MARK: - Channels, Quick Replies & Settings

    func addChannel(_ channel: FeedChannel) {
        if channels.contains(where: { $0.title.caseInsensitiveCompare(channel.title) == .orderedSame }) {
            return
        }
        channels.append(channel)
        persistAndSync(immediate: true)
    }

    func deleteChannels(at offsets: IndexSet) {
        for idx in offsets.sorted(by: >) where channels.indices.contains(idx) {
            channels.remove(at: idx)
        }
        if channels.isEmpty {
            channels = AppBrand.defaultChannels
        }
        if !channels.contains(where: { $0.id == activeChannel.id }) {
            activeChannel = channels[0]
        }
        persistAndSync(immediate: true)
    }

    func clearMediaAndFeedCache() {
        WatchImageCache.shared.clearAll()
        for acc in accounts {
            if let url = Self.cacheURL(filename: Self.cacheFilename(for: acc.id)) {
                try? FileManager.default.removeItem(at: url)
            }
        }
        showToast("Media cache cleared", isError: false)
    }

    func resetDefaults() {
        isSwitchingAccount = true
        settings = WatchQOLSettings()
        accounts = AppBrand.defaultAccounts
        activeAccountID = accounts[0].id
        channels = AppBrand.defaultChannels
        activeChannel = channels[0]
        savedPosts = []
        queuedPosts = []
        readPostOrder = []
        readPostIDs = []
        localSearches = []
        posts = AppBrand.previewPosts
        isSwitchingAccount = false
        persistLocalSearches()
        persistSaved()
        persistQueued()
        persistReadPostIDs()
        recomputeVisiblePosts()
        persistAndSync(immediate: true)
    }

    func persistAndSync(immediate: Bool = false) {
        guard !isApplyingRemoteContext else { return }
        syncCredentialsBackToActiveAccountIfNeeded()
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: settingsKey)
        }
        if let data = try? JSONEncoder().encode(accounts) {
            defaults.set(data, forKey: accountsKey)
        }
        defaults.set(activeAccountID.uuidString, forKey: activeAccountKey)
        if let data = try? JSONEncoder().encode(channels) {
            defaults.set(data, forKey: channelsKey)
        }
        scheduleSyncToCounterpart(immediate: immediate)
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

    private static func savedKey(for accountID: UUID) -> String {
        "\(AppBrand.storagePrefix).saved.\(accountID.uuidString)"
    }

    private static func loadSavedPosts(accountID: UUID, fallbackKey: String?) -> [SocialPost] {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: savedKey(for: accountID)),
           let decoded = try? JSONDecoder().decode([SocialPost].self, from: data) {
            return decoded
        }
        if let fallbackKey,
           let data = defaults.data(forKey: fallbackKey),
           let decoded = try? JSONDecoder().decode([SocialPost].self, from: data) {
            return decoded
        }
        return []
    }

    private func persistSaved() {
        if let data = try? JSONEncoder().encode(Array(savedPosts.prefix(30))) {
            UserDefaults.standard.set(data, forKey: Self.savedKey(for: activeAccountID))
        }
    }

    private static func queueKey(for accountID: UUID) -> String {
        "\(AppBrand.storagePrefix).queue.\(accountID.uuidString)"
    }

    private static func loadQueuedPosts(accountID: UUID) -> [SocialPost] {
        guard let data = UserDefaults.standard.data(forKey: queueKey(for: accountID)),
              let decoded = try? JSONDecoder().decode([SocialPost].self, from: data) else {
            return []
        }
        return decoded
    }

    private func persistQueued() {
        if let data = try? JSONEncoder().encode(Array(queuedPosts.prefix(25))) {
            UserDefaults.standard.set(data, forKey: Self.queueKey(for: activeAccountID))
        }
    }

    private static func readKey(for accountID: UUID) -> String {
        "\(AppBrand.storagePrefix).read.\(accountID.uuidString)"
    }

    private static func loadReadPostOrder(accountID: UUID) -> [String] {
        let defaults = UserDefaults.standard
        let key = readKey(for: accountID)
        let rawList: [String]
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([String].self, from: data) {
            rawList = decoded
        } else if let legacy = defaults.stringArray(forKey: key) {
            rawList = legacy
        } else {
            return []
        }
        var seen = Set<String>()
        var deduped: [String] = []
        for id in rawList where seen.insert(id).inserted {
            deduped.append(id)
        }
        return Array(deduped.suffix(300))
    }

    private func persistReadPostIDs() {
        let capped = Array(readPostOrder.suffix(300))
        if let data = try? JSONEncoder().encode(capped) {
            UserDefaults.standard.set(data, forKey: Self.readKey(for: activeAccountID))
        }
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static func todayDateString() -> String {
        dayFormatter.string(from: Date())
    }

    // MARK: - Background Per-Account Offline Disk Cache

    private static func cacheFilename(for accountID: UUID) -> String {
        "\(AppBrand.storagePrefix).feedcache.\(accountID.uuidString).json"
    }

    private func scheduleDiskCacheSave(_ items: [SocialPost]) {
        let snapshot = Array(items.prefix(35))
        let filename = Self.cacheFilename(for: activeAccountID)
        diskSaveTask?.cancel()
        diskSaveTask = Task.detached(priority: .utility) {
            guard !Task.isCancelled,
                  let url = Self.cacheURL(filename: filename),
                  let data = try? JSONEncoder().encode(snapshot) else {
                return
            }
            try? data.write(to: url, options: .atomic)
        }
    }

    private static func loadDiskCache(filename: String) -> [SocialPost]? {
        guard let url = cacheURL(filename: filename),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([SocialPost].self, from: data),
              !decoded.isEmpty else {
            return nil
        }
        return decoded
    }

    nonisolated private static func cacheURL(filename: String) -> URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent(filename)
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
            try session.updateApplicationContext([contextKey: data])
            syncStatus = "Synced"
        } catch {
            syncStatus = "Sync pending"
        }
    }

    private func buildWatchSafePayloadData() -> Data? {
        let encoder = JSONEncoder()
        let maxPayloadBytes = 55_000

        func slimPosts(
            _ source: [SocialPost],
            maxItems: Int,
            maxComments: Int,
            maxBodyChars: Int?,
            trimGallery: Bool
        ) -> [SocialPost] {
            source.prefix(maxItems).map { post in
                var slim = post
                slim.comments = maxComments > 0 ? Array(post.comments.prefix(maxComments)) : []
                if let limit = maxBodyChars, slim.body.count > limit {
                    slim.body = String(slim.body.prefix(limit))
                }
                if trimGallery && slim.mediaGalleryURLStrings.count > 1 {
                    slim.mediaGalleryURLStrings = Array(slim.mediaGalleryURLStrings.prefix(1))
                }
                return slim
            }
        }

        // Progressively compact payload so updateApplicationContext NEVER hits WCErrorCodePayloadTooLarge (64KB)
        let tiers: [(saved: Int, queued: Int, savedComments: Int, queuedComments: Int, bodyLimit: Int?, trimGallery: Bool)] = [
            (15, 10, 3, 2, nil, false),
            (12, 10, 0, 0, 600, false),
            (8, 8, 0, 0, 320, true),
            (4, 4, 0, 0, 180, true)
        ]

        for tier in tiers {
            let payload = SyncPayload(
                settings: settings,
                channels: channels,
                savedPosts: slimPosts(savedPosts, maxItems: tier.saved, maxComments: tier.savedComments, maxBodyChars: tier.bodyLimit, trimGallery: tier.trimGallery),
                queuedPosts: slimPosts(queuedPosts, maxItems: tier.queued, maxComments: tier.queuedComments, maxBodyChars: tier.bodyLimit, trimGallery: tier.trimGallery),
                accounts: accounts,
                activeAccountID: activeAccountID,
                updatedAt: Date()
            )
            if let data = try? encoder.encode(payload), data.count <= maxPayloadBytes {
                return data
            }
        }

        let minimalPayload = SyncPayload(
            settings: settings,
            channels: channels,
            savedPosts: nil,
            queuedPosts: nil,
            accounts: accounts,
            activeAccountID: activeAccountID,
            updatedAt: Date()
        )
        guard let minimalData = try? encoder.encode(minimalPayload), minimalData.count <= maxPayloadBytes else {
            return nil
        }
        return minimalData
    }

    private func applyIncomingContext(_ context: [String: Any]) {
        guard let data = context[contextKey] as? Data,
              let payload = try? JSONDecoder().decode(SyncPayload.self, from: data) else {
            return
        }
        isApplyingRemoteContext = true
        defer { isApplyingRemoteContext = false }

        let previousActiveID = activeAccountID
        if let incomingAccounts = payload.accounts, !incomingAccounts.isEmpty {
            accounts = incomingAccounts
            if let incomingActive = payload.activeAccountID,
               accounts.contains(where: { $0.id == incomingActive }) {
                activeAccountID = incomingActive
            } else if !accounts.contains(where: { $0.id == activeAccountID }) {
                activeAccountID = accounts[0].id
            }
            // Reload THIS device's own isolated searches for the active account — never overwritten by counterpart!
            localSearches = Self.loadLocalSearches(accountID: activeAccountID)
            if activeAccountID != previousActiveID {
                readPostOrder = Self.loadReadPostOrder(accountID: activeAccountID)
                readPostIDs = Set(readPostOrder)
                posts = Self.loadDiskCache(filename: Self.cacheFilename(for: activeAccountID)) ?? AppBrand.previewPosts
            }
        }

        settings = payload.settings
        if let active = accounts.first(where: { $0.id == activeAccountID }) {
            settings.apiToken = active.apiToken
            settings.customFeedURL = active.customFeedURL
        }

        if !payload.channels.isEmpty {
            channels = payload.channels
            if !channels.contains(where: { $0.id == activeChannel.id }) {
                activeChannel = channels[0]
            }
        }
        if let incomingQueued = payload.queuedPosts {
            queuedPosts = incomingQueued
            persistQueued()
        } else if activeAccountID != previousActiveID {
            queuedPosts = Self.loadQueuedPosts(accountID: activeAccountID)
        }

        if let incomingSaved = payload.savedPosts {
            savedPosts = incomingSaved
            let savedIds = Set(incomingSaved.map(\.id))
            for idx in posts.indices {
                posts[idx].isBookmarked = savedIds.contains(posts[idx].id)
            }
            for idx in queuedPosts.indices {
                queuedPosts[idx].isBookmarked = savedIds.contains(queuedPosts[idx].id)
            }
            persistSaved()
            persistQueued()
        } else if activeAccountID != previousActiveID {
            savedPosts = Self.loadSavedPosts(accountID: activeAccountID, fallbackKey: nil)
        }

        recomputeVisiblePosts()

        let defaults = UserDefaults.standard
        if let sData = try? JSONEncoder().encode(settings) { defaults.set(sData, forKey: settingsKey) }
        if let aData = try? JSONEncoder().encode(accounts) { defaults.set(aData, forKey: accountsKey) }
        defaults.set(activeAccountID.uuidString, forKey: activeAccountKey)
        if let cData = try? JSONEncoder().encode(channels) { defaults.set(cData, forKey: channelsKey) }
        syncStatus = "Synced"
    }
}

extension AppStore: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let existing = session.receivedApplicationContext
        Task { @MainActor in
            if activationState == .activated {
                self.syncStatus = "Ready"
                if !existing.isEmpty {
                    self.applyIncomingContext(existing)
                }
                if self.hasPendingSync {
                    self.pushToCounterpart()
                }
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in
            self.applyIncomingContext(applicationContext)
        }
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    #endif
}
