import Foundation

enum APIError: LocalizedError {
    case invalidURL, signInRequired, unauthorized, rateLimited, decodingFailed
    case httpStatus(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidURL: "Invalid Bluesky URL."
        case .signInRequired: "Sign in with your free Bluesky account in the Accounts tab to like, repost, or reply."
        case .unauthorized: "Bluesky session expired (401). Sign in again in the Accounts tab."
        case .rateLimited: "Bluesky rate limit reached (429). Try again in a moment."
        case .httpStatus(let code, let detail): "Bluesky error \(code): \(detail)"
        case .decodingFailed: "Could not read Bluesky feed response."
        }
    }
}

final class FeedAPIClient {
    private static let publicBase = "https://public.api.bsky.app"
    private static let defaultPDS = "https://bsky.social"
    private static let hotClassicFeed = "at://did:plc:z72i7hdynmk6r22z27h6tvur/app.bsky.feed.generator/hot-classic"
    private static let excludedHosts: Set<String> = ["bsky.app", "bsky.social"]

    // MARK: - Native Bluesky Sign-In (Synced Automatically from iPhone to Apple Watch)

    func signIn(identifier: String, secret: String, instanceHost: String, totp: String = "") async throws -> NativeSignInResult {
        let cleanID = identifier.trimmed.replacingOccurrences(of: "@", with: "")
        let cleanSecret = secret.trimmed
        guard !cleanID.isEmpty, !cleanSecret.isEmpty else {
            throw APIError.httpStatus(400, "Enter your Bluesky handle/email and password.")
        }
        let host = normalizedHost(instanceHost)
        guard let url = URL(string: "\(host)/xrpc/com.atproto.server.createSession") else { throw APIError.invalidURL }
        var body: [String: Any] = ["identifier": cleanID, "password": cleanSecret]
        if !totp.trimmed.isEmpty { body["authFactorToken"] = totp.trimmed }

        let data = try await send(url: url, method: "POST", token: nil, jsonBody: body)
        let session = try JSONDecoder().decode(BskySessionResponse.self, from: data)
        let handle = session.handle.hasPrefix("@") ? session.handle : "@\(session.handle)"
        return NativeSignInResult(
            label: handle,
            handle: handle,
            accessToken: session.accessJwt,
            refreshToken: session.refreshJwt,
            accountDID: session.did,
            instanceHost: host
        )
    }

    func refreshSessionIfNeeded(settings: WatchQOLSettings) async throws -> (accessToken: String, refreshToken: String)? {
        let refresh = settings.refreshToken.trimmed
        guard !refresh.isEmpty else { return nil }
        let host = normalizedHost(settings.instanceHost)
        guard let url = URL(string: "\(host)/xrpc/com.atproto.server.refreshSession") else { return nil }
        let data = try await send(url: url, method: "POST", token: refresh)
        let refreshed = try JSONDecoder().decode(BskySessionResponse.self, from: data)
        return (refreshed.accessJwt, refreshed.refreshJwt)
    }

    // MARK: - Native Feeds

    func fetchFeed(channel: FeedChannel, settings: WatchQOLSettings, cursor: String? = nil) async throws -> FeedPage {
        if channel.query.lowercased().hasPrefix("rss:") {
            let rssURL = String(channel.query.dropFirst(4)).trimmed
            return FeedPage(posts: try await UniversalFeedParser.fetch(urlString: rssURL), nextCursor: nil)
        }
        let custom = settings.customFeedURL.trimmed
        if !custom.isEmpty {
            return FeedPage(posts: try await UniversalFeedParser.fetch(urlString: custom), nextCursor: nil)
        }

        let token = settings.apiToken.trimmed
        let host = token.isEmpty ? Self.publicBase : normalizedHost(settings.instanceHost)
        let q = channel.query.trimmed

        if q == "following" || q == "home" {
            if !token.isEmpty {
                var items = [URLQueryItem(name: "limit", value: "25")]
                if let cursor, !cursor.isEmpty { items.append(URLQueryItem(name: "cursor", value: cursor)) }
                let url = try buildURL(base: "\(host)/xrpc/app.bsky.feed.getTimeline", query: items)
                let data = try await send(url: url, method: "GET", token: token)
                return try decodeFeedResponse(data)
            } else {
                return try await fetchGeneratorFeed(uri: Self.hotClassicFeed, host: Self.publicBase, token: nil, cursor: cursor)
            }
        }

        if q.lowercased().hasPrefix("at://") {
            return try await fetchGeneratorFeed(uri: q, host: host, token: token.isEmpty ? nil : token, cursor: cursor)
        }

        if q.hasPrefix("@") {
            let actor = String(q.dropFirst()).trimmed
            var items = [URLQueryItem(name: "actor", value: actor), URLQueryItem(name: "limit", value: "25")]
            if let cursor, !cursor.isEmpty { items.append(URLQueryItem(name: "cursor", value: cursor)) }
            let url = try buildURL(base: "\(host)/xrpc/app.bsky.feed.getAuthorFeed", query: items)
            let data = try await send(url: url, method: "GET", token: token.isEmpty ? nil : token)
            return try decodeFeedResponse(data)
        }

        let posts = try await searchPosts(query: q, settings: settings)
        return FeedPage(posts: posts, nextCursor: nil)
    }

    private func fetchGeneratorFeed(uri: String, host: String, token: String?, cursor: String?) async throws -> FeedPage {
        var items = [URLQueryItem(name: "feed", value: uri), URLQueryItem(name: "limit", value: "25")]
        if let cursor, !cursor.isEmpty { items.append(URLQueryItem(name: "cursor", value: cursor)) }
        let url = try buildURL(base: "\(host)/xrpc/app.bsky.feed.getFeed", query: items)
        let data = try await send(url: url, method: "GET", token: token)
        return try decodeFeedResponse(data)
    }

    // MARK: - Live Search (Works Logged In & Logged Out)

    func searchPosts(query: String, settings: WatchQOLSettings) async throws -> [SocialPost] {
        let trimmed = query.trimmed
        guard !trimmed.isEmpty else { return [] }
        let custom = settings.customFeedURL.trimmed
        if !custom.isEmpty {
            let needle = trimmed.lowercased()
            return try await UniversalFeedParser.fetch(urlString: custom).filter {
                "\($0.title ?? "") \($0.body) \($0.author) \($0.handle)".lowercased().contains(needle)
            }
        }

        let token = settings.apiToken.trimmed
        if !token.isEmpty {
            let host = normalizedHost(settings.instanceHost)
            let url = try buildURL(
                base: "\(host)/xrpc/app.bsky.feed.searchPosts",
                query: [URLQueryItem(name: "q", value: trimmed), URLQueryItem(name: "limit", value: "20")]
            )
            let data = try await send(url: url, method: "GET", token: token)
            let resp = try JSONDecoder().decode(BskySearchPostsResponse.self, from: data)
            return resp.posts.map { mapPost($0, isRepost: false) }
        }

        // Logged-out fallback: search public Bluesky handles via searchActorsTypeahead and fetch their latest posts.
        let cleanActorQuery = trimmed.hasPrefix("@") ? String(trimmed.dropFirst()) : trimmed
        let actorURL = try buildURL(
            base: "\(Self.publicBase)/xrpc/app.bsky.actor.searchActorsTypeahead",
            query: [URLQueryItem(name: "q", value: cleanActorQuery), URLQueryItem(name: "limit", value: "3")]
        )
        let actorData = try await send(url: actorURL, method: "GET", token: nil)
        let actorResp = try JSONDecoder().decode(BskyActorTypeaheadResponse.self, from: actorData)
        var collected: [SocialPost] = []
        var seen = Set<String>()
        for actor in actorResp.actors.prefix(3) {
            if let feedURL = try? buildURL(
                base: "\(Self.publicBase)/xrpc/app.bsky.feed.getAuthorFeed",
                query: [URLQueryItem(name: "actor", value: actor.handle), URLQueryItem(name: "limit", value: "6")]
            ),
               let feedData = try? await send(url: feedURL, method: "GET", token: nil),
               let page = try? decodeFeedResponse(feedData) {
                for post in page.posts where seen.insert(post.id).inserted {
                    collected.append(post)
                }
            }
        }
        return collected
    }

    // MARK: - Live Comments / Replies

    func fetchComments(for post: SocialPost, settings: WatchQOLSettings) async throws -> [SocialComment] {
        guard post.id.hasPrefix("at://") else { return post.comments }
        let token = settings.apiToken.trimmed
        let host = token.isEmpty ? Self.publicBase : normalizedHost(settings.instanceHost)
        let url = try buildURL(
            base: "\(host)/xrpc/app.bsky.feed.getPostThread",
            query: [URLQueryItem(name: "uri", value: post.id), URLQueryItem(name: "depth", value: "3")]
        )
        let data = try await send(url: url, method: "GET", token: token.isEmpty ? nil : token)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let thread = root["thread"] as? [String: Any],
              let replies = thread["replies"] as? [[String: Any]] else { return post.comments }

        var result: [SocialComment] = []
        func collect(_ items: [[String: Any]], depth: Int) {
            for item in items where result.count < 24 {
                guard let p = item["post"] as? [String: Any],
                      let record = p["record"] as? [String: Any],
                      let text = record["text"] as? String, !text.trimmed.isEmpty else { continue }
                let authorObj = p["author"] as? [String: Any]
                let handle = (authorObj?["handle"] as? String) ?? "bsky"
                let displayName = (authorObj?["displayName"] as? String)?.trimmed
                let author = (displayName?.isEmpty == false ? displayName! : handle)
                let uri = (p["uri"] as? String) ?? UUID().uuidString
                let createdAt = record["createdAt"] as? String
                let likes = (p["likeCount"] as? Int) ?? 0
                result.append(SocialComment(
                    id: uri,
                    author: author,
                    handle: "@\(handle)",
                    text: text.trimmed,
                    relativeTime: UniversalFeedParser.relativeTime(iso: createdAt),
                    score: likes,
                    depth: min(depth, 2)
                ))
                if depth < 2, let nested = item["replies"] as? [[String: Any]] {
                    collect(nested, depth: depth + 1)
                }
            }
        }
        collect(replies, depth: 0)
        return result
    }

    // MARK: - Connection Test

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
        if !token.isEmpty {
            do {
                let host = normalizedHost(settings.instanceHost)
                guard let url = URL(string: "\(host)/xrpc/com.atproto.server.getSession") else { throw APIError.invalidURL }
                let data = try await send(url: url, method: "GET", token: token)
                let info = try JSONDecoder().decode(BskyGetSessionResponse.self, from: data)
                let ms = elapsed()
                return ConnectionTestResult(ok: true, summary: "Signed in as @\(info.handle) (\(ms) ms)", latencyMs: ms)
            } catch {
                return ConnectionTestResult(ok: false, summary: error.localizedDescription, latencyMs: elapsed())
            }
        }
        do {
            let page = try await fetchGeneratorFeed(uri: Self.hotClassicFeed, host: Self.publicBase, token: nil, cursor: nil)
            let ms = elapsed()
            return ConnectionTestResult(ok: true, summary: "Bluesky Public Feed OK - \(page.posts.count) posts (\(ms) ms)", latencyMs: ms)
        } catch {
            return ConnectionTestResult(ok: false, summary: error.localizedDescription, latencyMs: elapsed())
        }
    }

    // MARK: - Authenticated Social Actions (Likes, Reposts, Replies, New Posts)

    func toggleLike(post: SocialPost, nowLiked: Bool, settings: WatchQOLSettings) async throws -> String? {
        try await toggleRecord(
            collection: "app.bsky.feed.like",
            post: post,
            active: nowLiked,
            existingRecordURI: post.viewerLikeURI,
            settings: settings
        )
    }

    func toggleDownvote(post: SocialPost, nowDownvoted: Bool, settings: WatchQOLSettings) async throws {
        // Bluesky uses Likes/Reposts rather than Downvotes
    }

    func toggleRepost(post: SocialPost, nowReposted: Bool, settings: WatchQOLSettings) async throws -> String? {
        try await toggleRecord(
            collection: "app.bsky.feed.repost",
            post: post,
            active: nowReposted,
            existingRecordURI: post.viewerRepostURI,
            settings: settings
        )
    }

    func toggleBookmark(post: SocialPost, nowBookmarked: Bool, settings: WatchQOLSettings) async throws {
        // Saved locally & synced to Apple Watch
    }

    func sendReply(to post: SocialPost, text: String, settings: WatchQOLSettings) async throws {
        let token = settings.apiToken.trimmed
        let did = settings.accountDID.trimmed
        guard !token.isEmpty, !did.isEmpty else { throw APIError.signInRequired }
        guard post.id.hasPrefix("at://"), let cid = post.remoteCID, !cid.isEmpty else { return }

        let host = normalizedHost(settings.instanceHost)
        guard let url = URL(string: "\(host)/xrpc/com.atproto.repo.createRecord") else { throw APIError.invalidURL }
        let ref: [String: String] = ["uri": post.id, "cid": cid]
        let record: [String: Any] = [
            "$type": "app.bsky.feed.post",
            "text": text,
            "createdAt": Self.isoTimestamp(),
            "reply": ["root": ref, "parent": ref]
        ]
        _ = try await send(url: url, method: "POST", token: token, jsonBody: [
            "repo": did,
            "collection": "app.bsky.feed.post",
            "record": record
        ])
    }

    func createPost(text: String, destination: String, settings: WatchQOLSettings) async throws {
        let token = settings.apiToken.trimmed
        let did = settings.accountDID.trimmed
        guard !token.isEmpty, !did.isEmpty else { throw APIError.signInRequired }
        let host = normalizedHost(settings.instanceHost)
        guard let url = URL(string: "\(host)/xrpc/com.atproto.repo.createRecord") else { throw APIError.invalidURL }
        let record: [String: Any] = [
            "$type": "app.bsky.feed.post",
            "text": text,
            "createdAt": Self.isoTimestamp()
        ]
        _ = try await send(url: url, method: "POST", token: token, jsonBody: [
            "repo": did,
            "collection": "app.bsky.feed.post",
            "record": record
        ])
    }

    // MARK: - Helpers

    private func toggleRecord(
        collection: String,
        post: SocialPost,
        active: Bool,
        existingRecordURI: String?,
        settings: WatchQOLSettings
    ) async throws -> String? {
        let token = settings.apiToken.trimmed
        let did = settings.accountDID.trimmed
        guard !token.isEmpty, !did.isEmpty else { throw APIError.signInRequired }
        guard post.id.hasPrefix("at://") else { return nil }
        let host = normalizedHost(settings.instanceHost)

        if active {
            guard let cid = post.remoteCID, !cid.isEmpty,
                  let url = URL(string: "\(host)/xrpc/com.atproto.repo.createRecord") else { return nil }
            let record: [String: Any] = [
                "$type": collection,
                "subject": ["uri": post.id, "cid": cid],
                "createdAt": Self.isoTimestamp()
            ]
            let data = try await send(url: url, method: "POST", token: token, jsonBody: [
                "repo": did,
                "collection": collection,
                "record": record
            ])
            return (try? JSONDecoder().decode(BskyCreateRecordResponse.self, from: data))?.uri
        } else {
            guard let recordURI = existingRecordURI,
                  let rkey = recordURI.split(separator: "/").last.map(String.init),
                  !rkey.isEmpty,
                  let url = URL(string: "\(host)/xrpc/com.atproto.repo.deleteRecord") else { return nil }
            _ = try await send(url: url, method: "POST", token: token, jsonBody: [
                "repo": did,
                "collection": collection,
                "rkey": rkey
            ])
            return nil
        }
    }

    private func normalizedHost(_ raw: String) -> String {
        var host = raw.trimmed
        if host.isEmpty { return Self.defaultPDS }
        if !host.lowercased().hasPrefix("http://") && !host.lowercased().hasPrefix("https://") {
            host = "https://\(host)"
        }
        while host.hasSuffix("/") { host.removeLast() }
        return host
    }

    private func buildURL(base: String, query: [URLQueryItem]) throws -> URL {
        guard var comps = URLComponents(string: base) else { throw APIError.invalidURL }
        comps.queryItems = query
        guard let url = comps.url else { throw APIError.invalidURL }
        return url
    }

    private static func isoTimestamp() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: Date())
    }

    private func send(url: URL, method: String, token: String?, jsonBody: [String: Any]? = nil) async throws -> Data {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 18
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let jsonBody {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: jsonBody)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 401 { throw APIError.unauthorized }
            if http.statusCode == 429 { throw APIError.rateLimited }
            if !(200...299).contains(http.statusCode) {
                let message = Self.extractErrorMessage(from: data) ?? "Request failed"
                throw APIError.httpStatus(http.statusCode, message)
            }
        }
        return data
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let msg = obj["message"] as? String, !msg.trimmed.isEmpty {
            return msg.trimmed
        }
        return String(data: data.prefix(140), encoding: .utf8)?.trimmed
    }

    private func decodeFeedResponse(_ data: Data) throws -> FeedPage {
        let resp = try JSONDecoder().decode(BskyFeedResponse.self, from: data)
        var seen = Set<String>()
        let posts = resp.feed.compactMap { item -> SocialPost? in
            guard seen.insert(item.post.uri).inserted else { return nil }
            let isRepost = item.reason?.type?.contains("reasonRepost") == true
            return mapPost(item.post, isRepost: isRepost)
        }
        return FeedPage(posts: posts, nextCursor: resp.cursor)
    }

    private func mapPost(_ p: BskyPostView, isRepost: Bool) -> SocialPost {
        let handle = p.author.handle
        let displayName = (p.author.displayName?.trimmed.isEmpty == false) ? p.author.displayName!.trimmed : handle
        let text = p.record?.text?.trimmed ?? ""
        let rkey = p.uri.split(separator: "/").last.map(String.init) ?? ""
        let webURL = rkey.isEmpty ? "https://bsky.app/profile/\(handle)" : "https://bsky.app/profile/\(handle)/post/\(rkey)"

        let media = extractMedia(from: p.embed)
        let labels = Set((p.labels ?? []).map { $0.val.lowercased() })
        let isNSFW = !labels.isDisjoint(with: ["porn", "sexual", "nudity", "nsfw", "graphic-media", "gore"])

        return SocialPost(
            id: p.uri,
            author: displayName,
            handle: "@\(handle)",
            isVerified: false,
            avatarInitials: UniversalFeedParser.initials(from: displayName),
            avatarColorHex: "1d9bf0",
            relativeTime: UniversalFeedParser.relativeTime(iso: p.record?.createdAt ?? p.indexedAt),
            body: text,
            imageURLString: media.primaryImage,
            mediaGalleryURLStrings: media.galleryImages,
            videoURLString: media.videoURL,
            videoDurationLabel: media.videoURL != nil ? "Video" : nil,
            externalLinkURLString: media.externalURL,
            externalLinkDomain: media.externalDomain,
            isNSFW: isNSFW,
            webURLString: webURL,
            likeCount: p.likeCount ?? 0,
            commentCount: p.replyCount ?? 0,
            repostCount: p.repostCount ?? 0,
            isLiked: p.viewer?.like != nil,
            isReposted: p.viewer?.repost != nil,
            isRepostItem: isRepost,
            remoteCID: p.cid,
            viewerLikeURI: p.viewer?.like,
            viewerRepostURI: p.viewer?.repost,
            sourceKind: "bsky"
        )
    }

    private func extractMedia(from embed: BskyEmbedView?) -> (primaryImage: String?, galleryImages: [String], videoURL: String?, externalURL: String?, externalDomain: String?) {
        guard let embed else { return (nil, [], nil, nil, nil) }
        let directImages = (embed.images ?? []).compactMap { $0.fullsize ?? $0.thumb }
        let nestedImages = (embed.media?.images ?? []).compactMap { $0.fullsize ?? $0.thumb }
        let gallery = directImages.isEmpty ? nestedImages : directImages

        let video = embed.playlist ?? embed.media?.playlist
        let thumb = embed.thumbnail ?? embed.media?.thumbnail ?? embed.external?.thumb ?? embed.media?.external?.thumb
        let primaryImage = gallery.first ?? thumb

        let extRaw = embed.external?.uri ?? embed.media?.external?.uri
        var extURL: String? = nil
        var extDomain: String? = nil
        if let extRaw, let parsed = URL(string: extRaw),
           let scheme = parsed.scheme?.lowercased(), scheme == "http" || scheme == "https",
           let host = UniversalFeedParser.cleanDomain(from: parsed),
           !Self.excludedHosts.contains(host) {
            extURL = extRaw
            extDomain = host
        }
        return (primaryImage, gallery, video, extURL, extDomain)
    }
}

// MARK: - Bluesky AT Protocol Decodables

private struct BskySessionResponse: Decodable {
    let did: String
    let handle: String
    let accessJwt: String
    let refreshJwt: String
}

private struct BskyGetSessionResponse: Decodable {
    let did: String
    let handle: String
}

private struct BskyCreateRecordResponse: Decodable {
    let uri: String
}

private struct BskyActorTypeaheadResponse: Decodable {
    struct Actor: Decodable { let handle: String }
    let actors: [Actor]
}

private struct BskySearchPostsResponse: Decodable {
    let posts: [BskyPostView]
}

private struct BskyFeedResponse: Decodable {
    struct FeedItem: Decodable {
        struct Reason: Decodable {
            let type: String?
            enum CodingKeys: String, CodingKey { case type = "$type" }
        }
        let post: BskyPostView
        let reason: Reason?
    }
    let cursor: String?
    let feed: [FeedItem]
}

private struct BskyPostView: Decodable {
    struct Author: Decodable {
        let did: String?
        let handle: String
        let displayName: String?
    }
    struct Record: Decodable {
        let text: String?
        let createdAt: String?
    }
    struct Viewer: Decodable {
        let like: String?
        let repost: String?
    }
    struct Label: Decodable {
        let val: String
    }
    let uri: String
    let cid: String
    let author: Author
    let record: Record?
    let embed: BskyEmbedView?
    let replyCount: Int?
    let repostCount: Int?
    let likeCount: Int?
    let indexedAt: String?
    let viewer: Viewer?
    let labels: [Label]?
}

private final class BskyEmbedView: Decodable {
    struct ImageView: Decodable {
        let thumb: String?
        let fullsize: String?
    }
    struct ExternalView: Decodable {
        let uri: String?
        let title: String?
        let thumb: String?
    }
    let images: [ImageView]?
    let playlist: String?
    let thumbnail: String?
    let external: ExternalView?
    let media: BskyEmbedView?
}
