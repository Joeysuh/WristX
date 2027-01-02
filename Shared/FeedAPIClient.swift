import Foundation

enum APIError: LocalizedError {
    case invalidURL
    case httpStatus(Int, String)
    case decodingFailed
    case requiresCompanionSession

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid feed URL."
        case .httpStatus(let code, let detail):
            return detail.isEmpty ? "Request failed (HTTP \(code))." : "\(detail) (HTTP \(code))."
        case .decodingFailed:
            return "Could not parse feed content."
        case .requiresCompanionSession:
            return "Sign in to \(AppBrand.platformName) in the iPhone app to sync your live feed."
        }
    }
}

/// Optional direct RSS / Atom / JSON Feed client (used when the user pins a custom RSS feed URL).
/// Live signed-in X & Reddit feeds are bridged directly from the user's authenticated iPhone session.
actor FeedAPIClient {
    func fetchFeed(channel: FeedChannel, settings: WatchQOLSettings, cursor: String? = nil) async throws -> FeedPage {
        if channel.query.hasPrefix("rss:") {
            let urlStr = String(channel.query.dropFirst(4))
            let items = try await UniversalFeedParser.fetch(urlString: urlStr)
            return FeedPage(posts: items, nextCursor: nil)
        }
        let custom = settings.customFeedURL.trimmed
        if !custom.isEmpty {
            let items = try await UniversalFeedParser.fetch(urlString: custom)
            return FeedPage(posts: items, nextCursor: nil)
        }
        throw APIError.requiresCompanionSession
    }

    func testConnection(settings: WatchQOLSettings) async -> ConnectionTestResult {
        let start = Date()
        let custom = settings.customFeedURL.trimmed
        guard !custom.isEmpty else {
            return ConnectionTestResult(ok: true, summary: "Using live signed-in \(AppBrand.platformName) iPhone session", latencyMs: 0)
        }
        do {
            let posts = try await UniversalFeedParser.fetch(urlString: custom)
            let ms = max(1, Int(Date().timeIntervalSince(start) * 1000))
            return ConnectionTestResult(ok: !posts.isEmpty, summary: posts.isEmpty ? "Feed returned 0 posts" : "Loaded \(posts.count) posts", latencyMs: ms)
        } catch {
            let ms = max(1, Int(Date().timeIntervalSince(start) * 1000))
            return ConnectionTestResult(ok: false, summary: error.localizedDescription, latencyMs: ms)
        }
    }
}
