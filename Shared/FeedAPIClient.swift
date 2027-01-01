import Foundation

enum APIError: LocalizedError {
    case invalidURL
    case missingToken
    case unauthorized
    case rateLimited
    case httpStatus(Int, String)
    case decodingFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid feed URL."
        case .missingToken: return "Add an X API v2 token in the WristX iPhone app."
        case .unauthorized: return "X API token was rejected (401). Check your token in the iPhone app."
        case .rateLimited: return "X API rate limit reached (429). Try again in a moment."
        case .httpStatus(let code, let detail): return "X API error \(code): \(detail)"
        case .decodingFailed: return "Could not read feed response."
        }
    }
}

final class FeedAPIClient {
    private var authUserIdByToken: [String: String] = [:]
    private var usernameIdCache: [String: String] = [:]

    private static let isoWithFractional: ISO8601DateFormatter = {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fmt
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime]
        return fmt
    }()

    func fetchFeed(channel: FeedChannel, settings: WatchQOLSettings, cursor: String? = nil) async throws -> FeedPage {
        let custom = settings.customFeedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty {
            let posts = try await fetchCustomJSON(urlString: custom)
            return FeedPage(posts: posts, nextCursor: nil)
        }

        let token = settings.apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            return FeedPage(posts: AppBrand.previewPosts, nextCursor: nil)
        }

        var extra: [URLQueryItem] = []
        if let cursor, !cursor.isEmpty {
            extra.append(URLQueryItem(name: "pagination_token", value: cursor))
        }

        let endpointURL: URL
        if channel.query.hasPrefix("@") {
            let username = String(channel.query.dropFirst())
            let uid = try await resolveUserId(username: username, token: token)
            endpointURL = try buildTimelineURL(base: "https://api.x.com/2/users/\(uid)/tweets", extraQuery: extra)
        } else if channel.query == "home" || channel.query == "following" {
            let meId = try await resolveAuthenticatedUserId(token: token)
            endpointURL = try buildTimelineURL(base: "https://api.x.com/2/users/\(meId)/timelines/reverse_chronological", extraQuery: extra)
        } else {
            let searchQuery = channel.query == "explore" ? "lang:en -is:retweet has:media" : "\(channel.query) -is:retweet"
            var searchItems = [URLQueryItem(name: "query", value: searchQuery)]
            if let cursor, !cursor.isEmpty {
                searchItems.append(URLQueryItem(name: "next_token", value: cursor))
            }
            endpointURL = try buildTimelineURL(
                base: "https://api.x.com/2/tweets/search/recent",
                extraQuery: searchItems
            )
        }

        let data = try await sendRequest(url: endpointURL, method: "GET", token: token, jsonBody: nil)
        return try decodeXTweetsResponse(data, quality: settings.mediaQuality)
    }

    func searchPosts(query: String, settings: WatchQOLSettings) async throws -> [SocialPost] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let custom = settings.customFeedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty {
            let all = try await fetchCustomJSON(urlString: custom)
            let needle = trimmed.lowercased()
            return all.filter {
                "\($0.title ?? "") \($0.body) \($0.author) \($0.handle)".lowercased().contains(needle)
            }
        }
        let searchChannel = FeedChannel(
            title: trimmed,
            query: trimmed,
            webURLString: AppBrand.searchWebURL(query: trimmed)?.absoluteString ?? AppBrand.primaryWebURLString,
            symbolName: "magnifyingglass"
        )
        let page = try await fetchFeed(channel: searchChannel, settings: settings, cursor: nil)
        return page.posts
    }

    func fetchComments(for post: SocialPost, settings: WatchQOLSettings) async throws -> [SocialComment] {
        let token = settings.apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, !post.id.hasPrefix("wx-preview"), !post.id.hasPrefix("local-") else {
            return post.comments
        }
        let query = "conversation_id:\(post.id) -is:retweet"
        let url = try buildTimelineURL(
            base: "https://api.x.com/2/tweets/search/recent",
            extraQuery: [URLQueryItem(name: "query", value: query)]
        )
        let data = try await sendRequest(url: url, method: "GET", token: token, jsonBody: nil)
        let page = try decodeXTweetsResponse(data, quality: settings.mediaQuality)
        return page.posts
            .filter { $0.id != post.id }
            .prefix(20)
            .map { reply in
                SocialComment(
                    id: reply.id,
                    author: reply.author,
                    handle: reply.handle,
                    text: reply.body,
                    relativeTime: reply.relativeTime,
                    score: reply.likeCount,
                    depth: 0
                )
            }
    }

    func testConnection(settings: WatchQOLSettings) async -> ConnectionTestResult {
        let start = Date()
        let custom = settings.customFeedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty {
            do {
                let posts = try await fetchCustomJSON(urlString: custom)
                let ms = Int(Date().timeIntervalSince(start) * 1000)
                return ConnectionTestResult(ok: true, summary: "Feed OK - \(posts.count) posts (\(ms) ms)", latencyMs: ms)
            } catch {
                let ms = Int(Date().timeIntervalSince(start) * 1000)
                return ConnectionTestResult(ok: false, summary: error.localizedDescription, latencyMs: ms)
            }
        }

        let token = settings.apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            return ConnectionTestResult(ok: false, summary: "Enter an X API v2 token or RSS / Atom / JSON Feed URL first.", latencyMs: 0)
        }

        do {
            guard let url = URL(string: "https://api.x.com/2/users/me") else { throw APIError.invalidURL }
            let data = try await sendRequest(url: url, method: "GET", token: token, jsonBody: nil)
            let decoded = try JSONDecoder().decode(XUserLookupResponse.self, from: data)
            authUserIdByToken[token] = decoded.data.id
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            let handle = decoded.data.username.map { "@\($0)" } ?? "ID \(decoded.data.id)"
            return ConnectionTestResult(ok: true, summary: "Connected as \(handle) (\(ms) ms)", latencyMs: ms)
        } catch {
            // App-only Bearer tokens can still read public search/user timelines even if /users/me returns 403
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            return ConnectionTestResult(ok: false, summary: error.localizedDescription, latencyMs: ms)
        }
    }

    func toggleLike(post: SocialPost, nowLiked: Bool, settings: WatchQOLSettings) async throws {
        let token = settings.apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, !post.id.hasPrefix("wx-preview"), !post.id.hasPrefix("local-") else { return }
        let meId = try await resolveAuthenticatedUserId(token: token)
        if nowLiked {
            guard let url = URL(string: "https://api.x.com/2/users/\(meId)/likes") else { throw APIError.invalidURL }
            _ = try await sendRequest(url: url, method: "POST", token: token, jsonBody: ["tweet_id": post.id])
        } else {
            guard let url = URL(string: "https://api.x.com/2/users/\(meId)/likes/\(post.id)") else { throw APIError.invalidURL }
            _ = try await sendRequest(url: url, method: "DELETE", token: token, jsonBody: nil)
        }
    }

    func toggleDownvote(post: SocialPost, nowDownvoted: Bool, settings: WatchQOLSettings) async throws {
        // X does not expose a public downvote API
    }

    func toggleRepost(post: SocialPost, nowReposted: Bool, settings: WatchQOLSettings) async throws {
        let token = settings.apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, !post.id.hasPrefix("wx-preview"), !post.id.hasPrefix("local-") else { return }
        let meId = try await resolveAuthenticatedUserId(token: token)
        if nowReposted {
            guard let url = URL(string: "https://api.x.com/2/users/\(meId)/retweets") else { throw APIError.invalidURL }
            _ = try await sendRequest(url: url, method: "POST", token: token, jsonBody: ["tweet_id": post.id])
        } else {
            guard let url = URL(string: "https://api.x.com/2/users/\(meId)/retweets/\(post.id)") else { throw APIError.invalidURL }
            _ = try await sendRequest(url: url, method: "DELETE", token: token, jsonBody: nil)
        }
    }

    func toggleBookmark(post: SocialPost, nowBookmarked: Bool, settings: WatchQOLSettings) async throws {
        let token = settings.apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, !post.id.hasPrefix("wx-preview"), !post.id.hasPrefix("local-") else { return }
        let meId = try await resolveAuthenticatedUserId(token: token)
        if nowBookmarked {
            guard let url = URL(string: "https://api.x.com/2/users/\(meId)/bookmarks") else { throw APIError.invalidURL }
            _ = try await sendRequest(url: url, method: "POST", token: token, jsonBody: ["tweet_id": post.id])
        } else {
            guard let url = URL(string: "https://api.x.com/2/users/\(meId)/bookmarks/\(post.id)") else { throw APIError.invalidURL }
            _ = try await sendRequest(url: url, method: "DELETE", token: token, jsonBody: nil)
        }
    }

    func sendReply(to post: SocialPost, text: String, settings: WatchQOLSettings) async throws {
        let token = settings.apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, !post.id.hasPrefix("wx-preview"), !post.id.hasPrefix("local-") else { return }
        guard let url = URL(string: "https://api.x.com/2/tweets") else { throw APIError.invalidURL }
        let payload: [String: Any] = [
            "text": text,
            "reply": ["in_reply_to_tweet_id": post.id]
        ]
        _ = try await sendRequest(url: url, method: "POST", token: token, jsonBody: payload)
    }

    func createPost(text: String, destination: String, settings: WatchQOLSettings) async throws {
        let token = settings.apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return }
        guard let url = URL(string: "https://api.x.com/2/tweets") else { throw APIError.invalidURL }
        _ = try await sendRequest(url: url, method: "POST", token: token, jsonBody: ["text": text])
    }

    // MARK: - Private helpers

    private func fetchCustomJSON(urlString: String) async throws -> [SocialPost] {
        guard let url = URL(string: urlString) else { throw APIError.invalidURL }
        var req = URLRequest(url: url)
        req.timeoutInterval = 18
        req.setValue("application/rss+xml, application/atom+xml, application/feed+json, application/json, application/xml, text/xml, */*", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw APIError.httpStatus(http.statusCode, "Custom feed failed")
        }
        return try UniversalFeedParser.parse(data: data, sourceURL: url)
    }

    private func buildTimelineURL(base: String, extraQuery: [URLQueryItem]) throws -> URL {
        guard var comps = URLComponents(string: base) else { throw APIError.invalidURL }
        var items = extraQuery
        items.append(contentsOf: [
            URLQueryItem(name: "max_results", value: "20"),
            URLQueryItem(name: "tweet.fields", value: "created_at,public_metrics,attachments,author_id,referenced_tweets,entities,possibly_sensitive"),
            URLQueryItem(name: "expansions", value: "author_id,attachments.media_keys"),
            URLQueryItem(name: "user.fields", value: "name,username,verified"),
            URLQueryItem(name: "media.fields", value: "type,url,preview_image_url,variants,duration_ms")
        ])
        comps.queryItems = items
        guard let url = comps.url else { throw APIError.invalidURL }
        return url
    }

    private func resolveAuthenticatedUserId(token: String) async throws -> String {
        if let cached = authUserIdByToken[token] { return cached }
        guard let url = URL(string: "https://api.x.com/2/users/me") else { throw APIError.invalidURL }
        let data = try await sendRequest(url: url, method: "GET", token: token, jsonBody: nil)
        let decoded = try JSONDecoder().decode(XUserLookupResponse.self, from: data)
        authUserIdByToken[token] = decoded.data.id
        return decoded.data.id
    }

    private func resolveUserId(username: String, token: String) async throws -> String {
        let key = username.lowercased()
        if let cached = usernameIdCache[key] { return cached }
        let encoded = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username
        guard let url = URL(string: "https://api.x.com/2/users/by/username/\(encoded)") else { throw APIError.invalidURL }
        let data = try await sendRequest(url: url, method: "GET", token: token, jsonBody: nil)
        let decoded = try JSONDecoder().decode(XUserLookupResponse.self, from: data)
        usernameIdCache[key] = decoded.data.id
        return decoded.data.id
    }

    private func sendRequest(url: URL, method: String, token: String, jsonBody: [String: Any]?) async throws -> Data {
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
                let snippet = String(data: data.prefix(140), encoding: .utf8) ?? "Request failed"
                throw APIError.httpStatus(http.statusCode, snippet)
            }
        }
        return data
    }

    private func decodeXTweetsResponse(_ data: Data, quality: MediaQualityMode) throws -> FeedPage {
        let resp = try JSONDecoder().decode(XTweetsResponse.self, from: data)
        let usersById = Dictionary(uniqueKeysWithValues: (resp.includes?.users ?? []).map { ($0.id, $0) })
        let mediaByKey = Dictionary(uniqueKeysWithValues: (resp.includes?.media ?? []).map { ($0.media_key, $0) })
        let targetBitrate = quality == .dataSaver ? 350_000 : 650_000

        let posts: [SocialPost] = (resp.data ?? []).map { tweet in
            let user = tweet.author_id.flatMap { usersById[$0] }
            let name = (user?.name ?? "X User").unescapingHTMLEntities
            let username = user?.username ?? "x"
            let initials = String(name.prefix(2)).uppercased()
            let mediaItems = (tweet.attachments?.media_keys ?? []).compactMap { mediaByKey[$0] }
            let firstVideo = mediaItems.first(where: { $0.type == "video" || $0.type == "animated_gif" })

            // Choose watch-optimal MP4 bitrate instead of accidentally picking a nil-bitrate entry
            let mp4Variants = (firstVideo?.variants ?? []).filter {
                $0.content_type == "video/mp4" && $0.url != nil
            }
            let bestMP4 = mp4Variants
                .min { lhs, rhs in
                    let lDiff = abs((lhs.bit_rate ?? 450_000) - targetBitrate)
                    let rDiff = abs((rhs.bit_rate ?? 450_000) - targetBitrate)
                    return lDiff < rDiff
                }?
                .url

            let photoURLs: [String] = mediaItems.compactMap { item in
                guard item.type == "photo", let url = item.url, !url.isEmpty else { return nil }
                return url
            }
            let imageURL = photoURLs.first ?? firstVideo?.preview_image_url
            let durationLabel = firstVideo?.duration_ms.map { ms -> String in
                let total = max(1, ms / 1000)
                return String(format: "%d:%02d", total / 60, total % 60)
            }
            let isRetweet = (tweet.referenced_tweets ?? []).contains { $0.type == "retweeted" }

            let externalLink = Self.extractExternalLink(from: tweet.entities)

            var cleanedText = tweet.text.unescapingHTMLEntities
            if imageURL != nil || bestMP4 != nil || externalLink != nil {
                cleanedText = Self.stripTrailingTcoURL(cleanedText)
            }

            return SocialPost(
                id: tweet.id,
                author: name,
                handle: "@\(username)",
                isVerified: user?.verified ?? false,
                avatarInitials: initials.isEmpty ? "X" : initials,
                avatarColorHex: "1d9bf0",
                community: nil,
                relativeTime: Self.relativeTimestamp(from: tweet.created_at),
                title: nil,
                body: cleanedText,
                imageURLString: imageURL,
                mediaGalleryURLStrings: photoURLs,
                videoURLString: bestMP4,
                videoDurationLabel: durationLabel,
                externalLinkURLString: externalLink?.url,
                externalLinkDomain: externalLink?.domain,
                isNSFW: tweet.possibly_sensitive ?? false,
                webURLString: "https://x.com/\(username)/status/\(tweet.id)",
                likeCount: tweet.public_metrics?.like_count ?? 0,
                commentCount: tweet.public_metrics?.reply_count ?? 0,
                repostCount: tweet.public_metrics?.retweet_count ?? 0,
                isLiked: false,
                isDownvoted: false,
                isReposted: false,
                isBookmarked: false,
                isRepostItem: isRetweet,
                comments: []
            )
        }

        return FeedPage(posts: posts, nextCursor: resp.meta?.next_token)
    }

    private static func extractExternalLink(from entities: XTweetsResponse.Tweet.Entities?) -> (url: String, domain: String)? {
        guard let urls = entities?.urls, !urls.isEmpty else { return nil }
        for item in urls {
            guard let expanded = item.expanded_url?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !expanded.isEmpty,
                  let parsed = URL(string: expanded),
                  let scheme = parsed.scheme?.lowercased(),
                  (scheme == "http" || scheme == "https"),
                  let rawHost = parsed.host?.lowercased() else {
                continue
            }
            let bareHost = rawHost.replacingOccurrences(of: "www.", with: "")
            if bareHost == "twitter.com" || bareHost.hasSuffix(".twitter.com") ||
               bareHost == "x.com" || bareHost.hasSuffix(".x.com") ||
               bareHost == "t.co" {
                continue
            }
            let displayDomain: String
            if !bareHost.isEmpty {
                displayDomain = bareHost
            } else if let display = item.display_url, !display.isEmpty {
                displayDomain = display.split(separator: "/").first.map(String.init) ?? display
            } else {
                displayDomain = rawHost
            }
            return (expanded, displayDomain)
        }
        return nil
    }

    private static func stripTrailingTcoURL(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let range = trimmed.range(of: #"https://t\.co/[A-Za-z0-9]+$"#, options: .regularExpression) else {
            return trimmed
        }
        return trimmed[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func relativeTimestamp(from iso: String?) -> String {
        guard let iso else { return "now" }
        let date = isoWithFractional.date(from: iso) ?? isoPlain.date(from: iso)
        guard let date else { return "now" }
        let diff = max(0, Int(Date().timeIntervalSince(date)))
        if diff < 60 { return "\(diff)s" }
        if diff < 3600 { return "\(diff / 60)m" }
        if diff < 86400 { return "\(diff / 3600)h" }
        return "\(diff / 86400)d"
    }
}

private struct XUserLookupResponse: Decodable {
    struct UserData: Decodable {
        let id: String
        let username: String?
    }
    let data: UserData
}

private struct XTweetsResponse: Decodable {
    struct Meta: Decodable {
        let next_token: String?
    }
    struct Tweet: Decodable {
        struct Metrics: Decodable {
            let like_count: Int?
            let reply_count: Int?
            let retweet_count: Int?
        }
        struct Attachments: Decodable { let media_keys: [String]? }
        struct Ref: Decodable { let type: String }
        struct Entities: Decodable {
            struct URLEntity: Decodable {
                let url: String?
                let expanded_url: String?
                let display_url: String?
            }
            let urls: [URLEntity]?
        }
        let id: String
        let text: String
        let author_id: String?
        let created_at: String?
        let public_metrics: Metrics?
        let attachments: Attachments?
        let referenced_tweets: [Ref]?
        let entities: Entities?
        let possibly_sensitive: Bool?
    }
    struct User: Decodable {
        let id: String
        let name: String
        let username: String
        let verified: Bool?
    }
    struct Media: Decodable {
        struct Variant: Decodable {
            let bit_rate: Int?
            let content_type: String?
            let url: String?
        }
        let media_key: String
        let type: String
        let url: String?
        let preview_image_url: String?
        let duration_ms: Int?
        let variants: [Variant]?
    }
    struct Includes: Decodable {
        let users: [User]?
        let media: [Media]?
    }
    let data: [Tweet]?
    let includes: Includes?
    let meta: Meta?
}
