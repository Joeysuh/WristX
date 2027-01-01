import Combine
import Foundation
import WatchConnectivity

@MainActor
final class AppStore: NSObject, ObservableObject {
    @Published var settings: WatchQOLSettings
    @Published var channels: [FeedChannel]
    @Published var activeChannel: FeedChannel
    @Published var posts: [SocialPost]
    @Published var savedPosts: [SocialPost]
    @Published var isLoading = false
    @Published var statusBanner: String?
    @Published var syncStatus = "Standalone"

    private let client = FeedAPIClient()
    private var sessionActivated = false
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
    }

    var visiblePosts: [SocialPost] {
        let keywords = settings.mutedKeywords
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        return posts.filter { post in
            if settings.mediaOnly && !post.hasMedia { return false }
            if settings.hideReposts && post.isRepostItem { return false }
            if !keywords.isEmpty {
                let haystack = "\(post.title ?? "") \(post.body) \(post.author) \(post.handle) \(post.community ?? "")".lowercased()
                if keywords.contains(where: { haystack.contains($0) }) { return false }
            }
            return true
        }
    }

    func refreshFeed(channel: FeedChannel? = nil) async {
        if let channel {
            activeChannel = channel
        }
        isLoading = true
        statusBanner = nil
        defer { isLoading = false }

        do {
            let fetched = try await client.fetchFeed(channel: activeChannel, settings: settings)
            let savedIds = Set(savedPosts.map(\.id))
            let merged = fetched.map { item -> SocialPost in
                var copy = item
                if savedIds.contains(copy.id) { copy.isBookmarked = true }
                return copy
            }
            posts = merged
            saveDiskCache(merged)
            if !settings.hasLiveNativeSource {
                statusBanner = "Preview feed · Connect API in iPhone app or tap Live Web"
            }
        } catch {
            statusBanner = error.localizedDescription
        }
    }

    func toggleLike(postID: String) {
        guard let idx = posts.firstIndex(where: { $0.id == postID }) else { return }
        let wasLiked = posts[idx].isLiked
        let wasDownvoted = posts[idx].isDownvoted
        posts[idx].isLiked.toggle()
        if posts[idx].isLiked {
            posts[idx].likeCount += wasDownvoted ? 2 : 1
            posts[idx].isDownvoted = false
        } else {
            posts[idx].likeCount = max(0, posts[idx].likeCount - 1)
        }
        let updatedPost = posts[idx]
        saveDiskCache(posts)

        Task {
            do {
                try await client.toggleLike(post: updatedPost, nowLiked: updatedPost.isLiked, settings: settings)
            } catch {
                if let i = posts.firstIndex(where: { $0.id == postID }) {
                    posts[i].isLiked = wasLiked
                    posts[i].isDownvoted = wasDownvoted
                }
                statusBanner = error.localizedDescription
            }
        }
    }

    func toggleDownvote(postID: String) {
        guard let idx = posts.firstIndex(where: { $0.id == postID }) else { return }
        let wasLiked = posts[idx].isLiked
        let wasDownvoted = posts[idx].isDownvoted
        posts[idx].isDownvoted.toggle()
        if posts[idx].isDownvoted {
            posts[idx].likeCount -= wasLiked ? 2 : 1
            posts[idx].isLiked = false
        } else {
            posts[idx].likeCount += 1
        }
        saveDiskCache(posts)
    }

    func toggleRepost(postID: String) {
        guard let idx = posts.firstIndex(where: { $0.id == postID }) else { return }
        let wasReposted = posts[idx].isReposted
        posts[idx].isReposted.toggle()
        posts[idx].repostCount += posts[idx].isReposted ? 1 : -1
        let updated = posts[idx]
        saveDiskCache(posts)

        Task {
            do {
                try await client.toggleRepost(post: updated, nowReposted: updated.isReposted, settings: settings)
            } catch {
                if let i = posts.firstIndex(where: { $0.id == postID }) {
                    posts[i].isReposted = wasReposted
                    posts[i].repostCount += wasReposted ? 1 : -1
                }
                statusBanner = error.localizedDescription
            }
        }
    }

    func toggleBookmark(postID: String) {
        guard let idx = posts.firstIndex(where: { $0.id == postID }) else { return }
        posts[idx].isBookmarked.toggle()
        let updated = posts[idx]
        if updated.isBookmarked {
            if !savedPosts.contains(where: { $0.id == updated.id }) {
                savedPosts.insert(updated, at: 0)
            }
        } else {
            savedPosts.removeAll { $0.id == updated.id }
        }
        persistSaved()
        saveDiskCache(posts)

        Task {
            try? await client.toggleBookmark(post: updated, nowBookmarked: updated.isBookmarked, settings: settings)
        }
    }

    func addComment(postID: String, text: String) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = posts.firstIndex(where: { $0.id == postID }) else { return false }

        let comment = SocialComment(
            author: "You",
            handle: AppBrand.platformName == "X" ? "@you" : "u/you",
            text: trimmed,
            relativeTime: "now",
            score: 1,
            depth: 0
        )
        posts[idx].comments.insert(comment, at: 0)
        posts[idx].commentCount += 1
        let targetPost = posts[idx]
        saveDiskCache(posts)

        do {
            try await client.sendReply(to: targetPost, text: trimmed, settings: settings)
            return true
        } catch {
            statusBanner = error.localizedDescription
            return false
        }
    }

    func submitNewPost(text: String, destination: String) async -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        do {
            try await client.createPost(text: trimmed, destination: destination, settings: settings)
            let localPost = SocialPost(
                id: "local-\(UUID().uuidString)",
                author: "You",
                handle: AppBrand.platformName == "X" ? "@you" : "u/you",
                isVerified: false,
                avatarInitials: "YO",
                avatarColorHex: "22c55e",
                community: destination.isEmpty ? nil : destination,
                relativeTime: "now",
                title: AppBrand.platformName == "Reddit" ? trimmed : nil,
                body: trimmed,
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
            saveDiskCache(posts)
            return true
        } catch {
            statusBanner = error.localizedDescription
            return false
        }
    }

    // MARK: - Channels & Settings

    func addChannel(_ channel: FeedChannel) {
        if channels.contains(where: { $0.title.caseInsensitiveCompare(channel.title) == .orderedSame }) {
            return
        }
        channels.append(channel)
        persistAndSync()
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
        persistAndSync()
    }

    func resetDefaults() {
        settings = WatchQOLSettings()
        channels = AppBrand.defaultChannels
        activeChannel = channels[0]
        persistAndSync()
    }

    func persistAndSync() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: settingsKey)
        }
        if let data = try? JSONEncoder().encode(channels) {
            defaults.set(data, forKey: channelsKey)
        }
        pushToCounterpart()
    }

    private func persistSaved() {
        if let data = try? JSONEncoder().encode(savedPosts) {
            UserDefaults.standard.set(data, forKey: savedKey)
        }
    }

    // MARK: - Offline Disk Cache

    private func saveDiskCache(_ items: [SocialPost]) {
        guard let url = Self.cacheURL(filename: cacheFilename),
              let data = try? JSONEncoder().encode(Array(items.prefix(30))) else {
            return
        }
        try? data.write(to: url, options: .atomic)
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

    private static func cacheURL(filename: String) -> URL? {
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
            activateConnectivityIfNeeded()
            return
        }
        let payload = SyncPayload(settings: settings, channels: channels)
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
        settings = payload.settings
        if !payload.channels.isEmpty {
            channels = payload.channels
            if !channels.contains(where: { $0.id == activeChannel.id }) {
                activeChannel = channels[0]
            }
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
