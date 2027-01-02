import Foundation

enum APIError: LocalizedError {
    case invalidURL, missingToken, unauthorized, rateLimited, decodingFailed
    case httpStatus(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidURL: "Invalid feed URL."
        case .missingToken: "Add an X API v2 token in the WristX iPhone app."
        case .unauthorized: "X API token was rejected (401). Check your token in the iPhone app."
        case .rateLimited: "X API rate limit reached (429). Try again in a moment."
        case .httpStatus(let code, let detail): "X API error \(code): \(detail)"
        case .decodingFailed: "Could not read feed response."
        }
    }
}

final class FeedAPIClient {
    private var authUserIdByToken: [String: String] = [:]
    private var usernameIdCache: [String: String] = [:]
    private static let excludedHosts: Set<String> = ["twitter.com", "x.com", "t.co"]

    func fetchFeed(channel: FeedChannel, settings: WatchQOLSettings, cursor: String? = nil) async throws -> FeedPage {
        let custom = settings.customFeedURL.trimmed
        if !custom.isEmpty {
            return FeedPage(posts: try await UniversalFeedParser.fetch(urlString: custom), nextCursor: nil)
        }
        let token = settings.apiToken.trimmed
        guard !token.isEmpty else { return FeedPage(posts: AppBrand.previewPosts, nextCursor: nil) }

        let endpointURL: URL
        if channel.query.hasPrefix("@") {
            let uid = try await resolveUserId(username: String(channel.query.dropFirst()), token: token)
            let extra = cursor.flatMap { $0.isEmpty ? nil : [URLQueryItem(name: "pagination_token", value: $0)] } ?? []
            endpointURL = try buildTimelineURL(base: "https://api.x.com/2/users/\(uid)/tweets", extra: extra)
        } else if channel.query == "home" || channel.query == "following" {
            let meId = try await resolveAuthenticatedUserId(token: token)
            let extra = cursor.flatMap { $0.isEmpty ? nil : [URLQueryItem(name: "pagination_token", value: $0)] } ?? []
            endpointURL = try buildTimelineURL(base: "https://api.x.com/2/users/\(meId)/timelines/reverse_chronological", extra: extra)
        } else {
            let q = channel.query == "explore" ? "lang:en -is:retweet has:media" : "\(channel.query) -is:retweet"
            var extra = [URLQueryItem(name: "query", value: q)]
            if let cursor, !cursor.isEmpty { extra.append(URLQueryItem(name: "next_token", value: cursor)) }
            endpointURL = try buildTimelineURL(base: "https://api.x.com/2/tweets/search/recent", extra: extra)
        }
        let data = try await send(url: endpointURL, method: "GET", token: token)
        return try decodeTweets(data, quality: settings.mediaQuality)
    }

    func searchPosts(query: String, settings: WatchQOLSettings) async throws -> [SocialPost] {
        let trimmed = query.trimmed
        guard !trimmed.isEmpty else { return [] }
        let custom = settings.customFeedURL.trimmed
        if !custom.isEmpty {
            let needle = trimmed.lowercased()
            return try await UniversalFeedParser.fetch(urlString: custom).filter {
                "\($0.title ?? "") \($0.body) \($0.author) \($0.handle) \($0.flairText ?? "")".lowercased().contains(needle)
            }
        }
        let ch = FeedChannel(title: trimmed, query: trimmed, webURLString: AppBrand.searchWebURL(query: trimmed)?.absoluteString ?? AppBrand.primaryWebURLString, symbolName: "magnifyingglass")
        return try await fetchFeed(channel: ch, settings: settings).posts
    }

    func fetchComments(for post: SocialPost, settings: WatchQOLSettings) async throws -> [SocialComment] {
        guard let token = liveToken(settings, postID: post.id) else { return post.comments }
        let url = try buildTimelineURL(base: "https://api.x.com/2/tweets/search/recent", extra: [URLQueryItem(name: "query", value: "conversation_id:\(post.id) -is:retweet")])
        let data = try await send(url: url, method: "GET", token: token)
        let page = try decodeTweets(data, quality: settings.mediaQuality)
        return page.posts.filter { $0.id != post.id }.prefix(20).map {
            SocialComment(id: $0.id, author: $0.author, handle: $0.handle, text: $0.body, relativeTime: $0.relativeTime, score: $0.likeCount)
        }
    }

    func testConnection(settings: WatchQOLSettings) async -> ConnectionTestResult {
        let start = Date()
        let elapsed = { Int(Date().timeIntervalSince(start) * 1000) }
        let custom = settings.customFeedURL.trimmed
        if !custom.isEmpty {
            do {
                let posts = try await UniversalFeedParser.fetch(urlString: custom)
                let ms = elapsed()
                return ConnectionTestResult(ok: true, summary: "Feed OK - \(posts.count) posts (\(ms) ms)", latencyMs: ms)
            } catch {
                return ConnectionTestResult(ok: false, summary: error.localizedDescription, latencyMs: elapsed())
            }
        }
        let token = settings.apiToken.trimmed
        guard !token.isEmpty else {
            return ConnectionTestResult(ok: false, summary: "Enter an X API v2 token or RSS / Atom / JSON Feed URL first.", latencyMs: 0)
        }
        do {
            let user = try await fetchUser(path: "me", token: token)
            authUserIdByToken[token] = user.id
            let ms = elapsed()
            return ConnectionTestResult(ok: true, summary: "Connected as \(user.username.map { "@\($0)" } ?? "ID \(user.id)") (\(ms) ms)", latencyMs: ms)
        } catch {
            // App-only Bearer tokens can still read public search/user timelines even if /users/me returns 403
            return ConnectionTestResult(ok: false, summary: error.localizedDescription, latencyMs: elapsed())
        }
    }

    func toggleLike(post: SocialPost, nowLiked: Bool, settings: WatchQOLSettings) async throws {
        try await toggleUserAction("likes", postID: post.id, active: nowLiked, settings: settings)
    }

    func toggleDownvote(post: SocialPost, nowDownvoted: Bool, settings: WatchQOLSettings) async throws {
        // X does not expose a public downvote API
    }

    func toggleRepost(post: SocialPost, nowReposted: Bool, settings: WatchQOLSettings) async throws {
        try await toggleUserAction("retweets", postID: post.id, active: nowReposted, settings: settings)
    }

    func toggleBookmark(post: SocialPost, nowBookmarked: Bool, settings: WatchQOLSettings) async throws {
        try await toggleUserAction("bookmarks", postID: post.id, active: nowBookmarked, settings: settings)
    }

    func sendReply(to post: SocialPost, text: String, settings: WatchQOLSettings) async throws {
        guard let token = liveToken(settings, postID: post.id),
              let url = URL(string: "https://api.x.com/2/tweets") else { return }
        _ = try await send(url: url, method: "POST", token: token, jsonBody: ["text": text, "reply": ["in_reply_to_tweet_id": post.id]])
    }

    func createPost(text: String, destination: String, settings: WatchQOLSettings) async throws {
        let token = settings.apiToken.trimmed
        guard !token.isEmpty, let url = URL(string: "https://api.x.com/2/tweets") else { return }
        _ = try await send(url: url, method: "POST", token: token, jsonBody: ["text": text])
    }

    // MARK: - Helpers

    private func liveToken(_ settings: WatchQOLSettings, postID: String) -> String? {
        let token = settings.apiToken.trimmed
        guard !token.isEmpty, !postID.hasPrefix("wx-preview"), !postID.hasPrefix("local-") else { return nil }
        return token
    }

    private func toggleUserAction(_ resource: String, postID: String, active: Bool, settings: WatchQOLSettings) async throws {
        guard let token = liveToken(settings, postID: postID) else { return }
        let meId = try await resolveAuthenticatedUserId(token: token)
        let path = active ? "https://api.x.com/2/users/\(meId)/\(resource)" : "https://api.x.com/2/users/\(meId)/\(resource)/\(postID)"
        guard let url = URL(string: path) else { throw APIError.invalidURL }
        _ = try await send(url: url, method: active ? "POST" : "DELETE", token: token, jsonBody: active ? ["tweet_id": postID] : nil)
    }

    private func buildTimelineURL(base: String, extra: [URLQueryItem]) throws -> URL {
        guard var comps = URLComponents(string: base) else { throw APIError.invalidURL }
        comps.queryItems = extra + [
            URLQueryItem(name: "max_results", value: "20"),
            URLQueryItem(name: "tweet.fields", value: "created_at,public_metrics,attachments,author_id,referenced_tweets,entities,possibly_sensitive"),
            URLQueryItem(name: "expansions", value: "author_id,attachments.media_keys"),
            URLQueryItem(name: "user.fields", value: "name,username,verified"),
            URLQueryItem(name: "media.fields", value: "type,url,preview_image_url,variants,duration_ms")
        ]
        guard let url = comps.url else { throw APIError.invalidURL }
        return url
    }

    private func fetchUser(path: String, token: String) async throws -> XUserLookupResponse.UserData {
        guard let url = URL(string: "https://api.x.com/2/users/\(path)") else { throw APIError.invalidURL }
        let data = try await send(url: url, method: "GET", token: token)
        return try JSONDecoder().decode(XUserLookupResponse.self, from: data).data
    }

    private func resolveAuthenticatedUserId(token: String) async throws -> String {
        if let cached = authUserIdByToken[token] { return cached }
        let id = try await fetchUser(path: "me", token: token).id
        authUserIdByToken[token] = id
        return id
    }

    private func resolveUserId(username: String, token: String) async throws -> String {
        let key = username.lowercased()
        if let cached = usernameIdCache[key] { return cached }
        let encoded = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username
        let id = try await fetchUser(path: "by/username/\(encoded)", token: token).id
        usernameIdCache[key] = id
        return id
    }

    private func send(url: URL, method: String, token: String, jsonBody: [String: Any]? = nil) async throws -> Data {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 18
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let jsonBody {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: jsonBody)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 401 { throw APIError.unauthorized }
            if http.statusCode == 429 { throw APIError.rateLimited }
            if !(200...299).contains(http.statusCode) {
                throw APIError.httpStatus(http.statusCode, String(data: data.prefix(140), encoding: .utf8) ?? "Request failed")
            }
        }
        return data
    }

    private func decodeTweets(_ data: Data, quality: MediaQualityMode) throws -> FeedPage {
        let resp = try JSONDecoder().decode(XTweetsResponse.self, from: data)
        let usersById = Dictionary(uniqueKeysWithValues: (resp.includes?.users ?? []).map { ($0.id, $0) })
        let mediaByKey = Dictionary(uniqueKeysWithValues: (resp.includes?.media ?? []).map { ($0.media_key, $0) })
        let targetBitrate = quality == .dataSaver ? 350_000 : 650_000

        let posts: [SocialPost] = (resp.data ?? []).map { tweet in
            let user = tweet.author_id.flatMap { usersById[$0] }
            let name = (user?.name ?? "X User").unescapingHTMLEntities
            let username = user?.username ?? "x"
            let mediaItems = (tweet.attachments?.media_keys ?? []).compactMap { mediaByKey[$0] }
            let firstVideo = mediaItems.first { $0.type == "video" || $0.type == "animated_gif" }
            let bestMP4 = (firstVideo?.variants ?? [])
                .filter { $0.content_type == "video/mp4" && $0.url != nil }
                .min { abs(($0.bit_rate ?? 450_000) - targetBitrate) < abs(($1.bit_rate ?? 450_000) - targetBitrate) }?
                .url
            let photoURLs = mediaItems.compactMap { $0.type == "photo" ? $0.url.flatMap { $0.isEmpty ? nil : $0 } : nil }
            let imageURL = photoURLs.first ?? firstVideo?.preview_image_url
            let externalLink = Self.extractExternalLink(from: tweet.entities)
            var cleanedText = tweet.text.unescapingHTMLEntities.trimmed
            if imageURL != nil || bestMP4 != nil || externalLink != nil,
               let range = cleanedText.range(of: #"https://t\.co/[A-Za-z0-9]+$"#, options: .regularExpression) {
                cleanedText = String(cleanedText[..<range.lowerBound]).trimmed
            }

            return SocialPost(
                id: tweet.id,
                author: name,
                handle: "@\(username)",
                isVerified: user?.verified ?? false,
                avatarInitials: UniversalFeedParser.initials(from: name),
                avatarColorHex: "1d9bf0",
                relativeTime: UniversalFeedParser.relativeTime(iso: tweet.created_at),
                body: cleanedText,
                imageURLString: imageURL,
                mediaGalleryURLStrings: photoURLs,
                videoURLString: bestMP4,
                videoDurationLabel: firstVideo?.duration_ms.map { UniversalFeedParser.formatDuration(seconds: $0 / 1000) },
                externalLinkURLString: externalLink?.url,
                externalLinkDomain: externalLink?.domain,
                isNSFW: tweet.possibly_sensitive ?? false,
                webURLString: "https://x.com/\(username)/status/\(tweet.id)",
                likeCount: tweet.public_metrics?.like_count ?? 0,
                commentCount: tweet.public_metrics?.reply_count ?? 0,
                repostCount: tweet.public_metrics?.retweet_count ?? 0,
                isRepostItem: (tweet.referenced_tweets ?? []).contains { $0.type == "retweeted" }
            )
        }
        return FeedPage(posts: posts, nextCursor: resp.meta?.next_token)
    }

    private static func extractExternalLink(from entities: XTweetsResponse.Tweet.Entities?) -> (url: String, domain: String)? {
        for item in entities?.urls ?? [] {
            guard let expanded = item.expanded_url?.trimmed, !expanded.isEmpty,
                  let parsed = URL(string: expanded),
                  let scheme = parsed.scheme?.lowercased(), scheme == "http" || scheme == "https",
                  let host = UniversalFeedParser.cleanDomain(from: parsed),
                  !excludedHosts.contains(host),
                  !excludedHosts.contains(where: { host.hasSuffix(".\($0)") }) else { continue }
            return (expanded, host)
        }
        return nil
    }
}

private struct XUserLookupResponse: Decodable {
    struct UserData: Decodable { let id: String; let username: String? }
    let data: UserData
}

private struct XTweetsResponse: Decodable {
    struct Meta: Decodable { let next_token: String? }
    struct Tweet: Decodable {
        struct Metrics: Decodable { let like_count, reply_count, retweet_count: Int? }
        struct Attachments: Decodable { let media_keys: [String]? }
        struct Ref: Decodable { let type: String }
        struct Entities: Decodable {
            struct URLEntity: Decodable { let url, expanded_url, display_url: String? }
            let urls: [URLEntity]?
        }
        let id, text: String
        let author_id, created_at: String?
        let public_metrics: Metrics?
        let attachments: Attachments?
        let referenced_tweets: [Ref]?
        let entities: Entities?
        let possibly_sensitive: Bool?
    }
    struct User: Decodable { let id, name, username: String; let verified: Bool? }
    struct Media: Decodable {
        struct Variant: Decodable { let bit_rate: Int?; let content_type, url: String? }
        let media_key, type: String
        let url, preview_image_url: String?
        let duration_ms: Int?
        let variants: [Variant]?
    }
    struct Includes: Decodable { let users: [User]?; let media: [Media]? }
    let data: [Tweet]?
    let includes: Includes?
    let meta: Meta?
}
