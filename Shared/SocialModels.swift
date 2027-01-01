import Foundation

enum FeedViewStyle: String, Codable, CaseIterable, Identifiable {
    case bigCard = "bigCard"
    case compact = "compact"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bigCard: return "Big Cards"
        case .compact: return "Compact"
        }
    }
}

enum FeedTextSize: String, Codable, CaseIterable, Identifiable {
    case compact = "compact"
    case regular = "regular"
    case large = "large"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .compact: return "Small"
        case .regular: return "Medium"
        case .large: return "Large"
        }
    }
}

struct WatchQOLSettings: Codable, Equatable {
    var viewStyle: FeedViewStyle = .bigCard
    var textSize: FeedTextSize = .regular
    var autoPlayVideos: Bool = true
    var mutedByDefault: Bool = true
    var mediaOnly: Bool = false
    var hideReposts: Bool = false
    var hapticsEnabled: Bool = true
    var mutedKeywords: [String] = []
    /// Optional official API token (X API v2 OAuth2/Bearer token). Stored locally in app sandbox & synced via WatchConnectivity.
    var apiToken: String = ""
    /// Optional custom HTTPS JSON feed endpoint returning an array of SocialPost objects.
    var customFeedURL: String = ""
    /// Whether the fallback web session keeps login cookies.
    var staySignedInWeb: Bool = true

    var hasLiveNativeSource: Bool {
        !apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !customFeedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct FeedChannel: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var title: String
    var query: String
    var webURLString: String
    var symbolName: String

    init(
        id: UUID = UUID(),
        title: String,
        query: String,
        webURLString: String,
        symbolName: String = "sparkles"
    ) {
        self.id = id
        self.title = title
        self.query = query
        self.webURLString = webURLString
        self.symbolName = symbolName
    }

    var webURL: URL? { URL(string: webURLString) }
}

struct SocialComment: Identifiable, Codable, Equatable, Hashable {
    var id: String
    var author: String
    var handle: String
    var text: String
    var relativeTime: String
    var score: Int
    var depth: Int

    init(
        id: String = UUID().uuidString,
        author: String,
        handle: String,
        text: String,
        relativeTime: String = "now",
        score: Int = 1,
        depth: Int = 0
    ) {
        self.id = id
        self.author = author
        self.handle = handle
        self.text = text
        self.relativeTime = relativeTime
        self.score = score
        self.depth = depth
    }
}

struct SocialPost: Identifiable, Codable, Equatable, Hashable {
    var id: String
    var author: String
    var handle: String
    var isVerified: Bool
    var avatarInitials: String
    var avatarColorHex: String
    var community: String?
    var relativeTime: String
    var title: String?
    var body: String
    var imageURLString: String?
    var videoURLString: String?
    var videoDurationLabel: String?
    var webURLString: String
    var likeCount: Int
    var commentCount: Int
    var repostCount: Int
    var isLiked: Bool
    var isDownvoted: Bool
    var isReposted: Bool
    var isBookmarked: Bool
    var isRepostItem: Bool
    var comments: [SocialComment]

    var imageURL: URL? { imageURLString.flatMap(URL.init(string:)) }
    var videoURL: URL? { videoURLString.flatMap(URL.init(string:)) }
    var webURL: URL? { URL(string: webURLString) }
    var hasMedia: Bool { imageURL != nil || videoURL != nil }

    static func formatCount(_ count: Int) -> String {
        let absVal = abs(count)
        let prefix = count < 0 ? "-" : ""
        if absVal >= 1_000_000 {
            return "\(prefix)\(String(format: "%.1fM", Double(absVal) / 1_000_000.0).replacingOccurrences(of: ".0M", with: "M"))"
        }
        if absVal >= 1_000 {
            return "\(prefix)\(String(format: "%.1fK", Double(absVal) / 1_000.0).replacingOccurrences(of: ".0K", with: "K"))"
        }
        return "\(count)"
    }
}

struct SyncPayload: Codable {
    var settings: WatchQOLSettings
    var channels: [FeedChannel]
}
