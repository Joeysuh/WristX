import Combine
import Foundation
import WatchConnectivity

@MainActor
final class AppStore: NSObject, ObservableObject {
    @Published var settings: WatchQOLSettings {
        didSet {
            if settings != oldValue {
                recomputeVisiblePosts()
            }
        }
    }
    @Published var channels: [FeedChannel]
    @Published var activeChannel: FeedChannel
    @Published var posts: [SocialPost] {
        didSet {
            recomputeVisiblePosts()
        }
    }
    @Published private(set) var visiblePosts: [SocialPost] = []
    @Published var savedPosts: [SocialPost]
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

    private let settingsKey = "\(AppBrand.storagePrefix).settings"
    private let channelsKey = "\(AppBrand.storagePrefix).channels"
    private let savedKey = "\(AppBrand.storagePrefix).saved"
    private let cacheFilename = "\(AppBrand.storagePrefix).feedcache.json"
    private let contextKey = "sync_payload_v2"

    override init() {
        let defaults = UserDefaults.standard
        let loadedSettings: WatchQOLSettings
        if let data = defaults.data(forKey: "\(AppBrand.storagePrefix).settings"),
           let decoded = try? JSONDecoder().decode(WatchQOLSettings.self, from: data) {
            loadedSettings = decoded
        } else {
            loadedSettings = WatchQOLSettings()
        }

        let loadedChannels: [FeedChannel]
        if let data = defaults.data(forKey: "\(AppBrand.storagePrefix).channels"),
           let decoded = try? JSONDecoder().decode([FeedChannel].self, from: data),
           !decoded.isEmpty {
            loadedChannels = decoded
        } else {
            loadedChannels = AppBrand.defaultChannels
        }

        let loadedSaved: [SocialPost]
        if let data = defaults.data(forKey: "\(AppBrand.storagePrefix).saved"),
           let decoded = try? JSONDecoder().decode([SocialPost].self, from: data) {
            loadedSaved = decoded
        } else {
            loadedSaved = []
        }

        self.settings = loadedSettings
        self.channels = loadedChannels
        self.activeChannel = loadedChannels[0]
        self.savedPosts = loadedSaved
        self.posts = Self.loadDiskCache(filename: "\(AppBrand.storagePrefix).feedcache.json") ?? AppBrand.previewPosts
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
            if !keywords.isEmpty {
                let haystack = "\(post.title ?? "") \(post.body) \(post.author) \(post.handle) \(post.community ?? "")".lowercased()
                if keywords.contains(where: { haystack.contains($0) }) { return false }
            }
            return true
        }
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
                showToast("Preview feed · Connect API in iPhone app or tap Live Web", isError: false)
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
                // Keep any locally posted comments not yet returned by API
                let loadedIds = Set(loaded.map(\.id))
                let localOnly = p.comments.filter { !loadedIds.contains($0.id) && $0.relativeTime == "now" }
                p.comments = localOnly + loaded
            }
            scheduleDiskCacheSave(posts)
            persistSaved()
        } catch {
            // Keep existing comments silently if comment endpoint is rate-limited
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
            if let img = items[idx].imageURL {
                urls.append(img)
            }
        }
        WatchImageCache.shared.prefetch(urls: urls, maxPixelSize: settings.mediaQuality.cardImageMaxPixels)
    }

    func testAPIConnection() async {
        isTestingConnection = true
        defer { isTestingConnection = false }
        lastTestResult = await client.testConnection(settings: settings)
    }

    // MARK: - Post Actions (Synced across Feed + Saved Offline, with full rollback)

    func findPost(id: String) -> SocialPost? {
        posts.first(where: { $0.id == id }) ?? savedPosts.first(where: { $0.id == id })
    }

    private func mutatePost(id: String, _ mutation: (inout SocialPost) -> Void) {
        if let idx = posts.firstIndex(where: { $0.id == id }) {
            mutation(&posts[idx])
        }
        if let sIdx = savedPosts.firstIndex(where: { $0.id == id }) {
            mutation(&savedPosts[sIdx])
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

        if nowBookmarked {
            var copy = findPost(id: postID) ?? before
            copy.isBookmarked = true
            savedPosts.removeAll { $0.id == copy.id }
            savedPosts.insert(copy, at: 0)
            showToast("Saved offline & syncing to iPhone", isError: false)
        } else {
            savedPosts.removeAll { $0.id == postID }
            showToast("Removed from Saved", isError: false)
        }

        persistSaved()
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
        }
        persistSaved()
        scheduleDiskCacheSave(posts)
        scheduleSyncToCounterpart(immediate: false)
    }

    func addComment(postID: String, text: String) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let targetPost = findPost(id: postID) else { return false }

        let comment = SocialComment(
            author: AppBrand.platformName == "X" ? "You" : "u/you",
            handle: AppBrand.platformName == "X" ? "@you" : "u/you",
            text: trimmed,
            relativeTime: "now",
            score: 1,
            depth: 0
        )
        mutatePost(id: postID) { p in
            p.comments.insert(comment, at: 0)
            p.commentCount += 1
        }
        scheduleDiskCacheSave(posts)
        persistSaved()

        do {
            try await client.sendReply(to: targetPost, text: trimmed, settings: settings)
            return true
        } catch {
            // Roll back optimistic comment on live API failure
            mutatePost(id: postID) { p in
                p.comments.removeAll { $0.id == comment.id }
                p.commentCount = max(0, p.commentCount - 1)
            }
            scheduleDiskCacheSave(posts)
            persistSaved()
            showToast(error.localizedDescription, isError: true)
            return false
        }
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
                author: isX ? "You" : "u/you",
                handle: isX ? "@you" : (cleanDest.isEmpty ? "r/reddit" : cleanDest),
                isVerified: false,
                avatarInitials: "YO",
                avatarColorHex: "22c55e",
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
            showToast("Posted!", isError: false)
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
        if let url = Self.cacheURL(filename: cacheFilename) {
            try? FileManager.default.removeItem(at: url)
        }
        showToast("Media cache cleared", isError: false)
    }

    func resetDefaults() {
        settings = WatchQOLSettings()
        channels = AppBrand.defaultChannels
        activeChannel = channels[0]
        persistAndSync(immediate: true)
    }

    func persistAndSync(immediate: Bool = false) {
        guard !isApplyingRemoteContext else { return }
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: settingsKey)
        }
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

    private func persistSaved() {
        if let data = try? JSONEncoder().encode(Array(savedPosts.prefix(30))) {
            UserDefaults.standard.set(data, forKey: savedKey)
        }
    }

    // MARK: - Background Offline Disk Cache

    private func scheduleDiskCacheSave(_ items: [SocialPost]) {
        let snapshot = Array(items.prefix(35))
        let filename = cacheFilename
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

    // MARK: - WatchConnectivity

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
        // Keep payload well under WatchConnectivity's 64 KB applicationContext limit
        let compactSaved = savedPosts.prefix(15).map { post -> SocialPost in
            var slim = post
            slim.comments = Array(post.comments.prefix(3))
            return slim
        }
        let payload = SyncPayload(
            settings: settings,
            channels: channels,
            savedPosts: Array(compactSaved),
            updatedAt: Date()
        )
        guard let data = try? JSONEncoder().encode(payload) else { return }
        do {
            try session.updateApplicationContext([contextKey: data])
            syncStatus = "Synced"
        } catch {
            syncStatus = "Sync pending"
        }
    }

    private func applyIncomingContext(_ context: [String: Any]) {
        guard let data = context[contextKey] as? Data,
              let payload = try? JSONDecoder().decode(SyncPayload.self, from: data) else {
            return
        }
        isApplyingRemoteContext = true
        defer { isApplyingRemoteContext = false }

        settings = payload.settings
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
        let defaults = UserDefaults.standard
        if let sData = try? JSONEncoder().encode(settings) { defaults.set(sData, forKey: settingsKey) }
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
