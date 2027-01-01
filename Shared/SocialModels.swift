import Foundation
import SwiftUI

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

enum FeedSortOrder: String, Codable, CaseIterable, Identifiable {
    case hot = "hot"
    case new = "new"
    case top = "top"
    case rising = "rising"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .hot: return "Hot"
        case .new: return "New"
        case .top: return "Top"
        case .rising: return "Rising"
        }
    }
}

enum MediaQualityMode: String, Codable, CaseIterable, Identifiable {
    case auto = "auto"
    case dataSaver = "dataSaver"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Auto (Crisp)"
        case .dataSaver: return "Data Saver"
        }
    }

    var cardImageMaxPixels: CGFloat {
        switch self {
        case .auto: return 480
        case .dataSaver: return 300
        }
    }

    var preferredVideoPeakBitRate: Double {
        switch self {
        case .auto: return 850_000
        case .dataSaver: return 350_000
        }
    }
}

struct AccountProfile: Identifiable, Codable, Equatable, Hashable {
    static let paletteHexes = ["1d9bf0", "ff4500", "a855f7", "22c55e", "ec4899", "f59e0b", "64748b"]

    var id: UUID
    var label: String
    var handle: String
    var colorHex: String
    var apiToken: String
    var customFeedURL: String
    /// When true, Live Web opens in an isolated ephemeral session so cookies never mix with your primary account.
    var ephemeralWebSession: Bool

    init(
        id: UUID = UUID(),
        label: String,
        handle: String,
        colorHex: String,
        apiToken: String = "",
        customFeedURL: String = "",
        ephemeralWebSession: Bool = false
    ) {
        self.id = id
        self.label = label
        self.handle = handle
        self.colorHex = colorHex
        self.apiToken = apiToken
        self.customFeedURL = customFeedURL
        self.ephemeralWebSession = ephemeralWebSession
    }

    var badgeInitial: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "A" }
        return String(first).uppercased()
    }

    var hasLiveNativeSource: Bool {
        !apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !customFeedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var modeLabel: String {
        if !customFeedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Custom JSON"
        }
        if !apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Live API"
        }
        return ephemeralWebSession ? "Private Web" : "Live Web"
    }
}

struct DeviceSearchEntry: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var query: String
    var createdAt: Date

    init(id: UUID = UUID(), query: String, createdAt: Date = Date()) {
        self.id = id
        self.query = query
        self.createdAt = createdAt
    }
}

struct WatchQOLSettings: Codable, Equatable {
    static let defaultQuickReplies = ["Great post", "Agreed", "Incredible", "Thanks"]

    var viewStyle: FeedViewStyle = .bigCard
    var textSize: FeedTextSize = .regular
    var sortOrder: FeedSortOrder = .hot
    var mediaQuality: MediaQualityMode = .auto
    var autoPlayVideos: Bool = true
    var mutedByDefault: Bool = true
    var mediaOnly: Bool = false
    var hideReposts: Bool = false
    var hapticsEnabled: Bool = true
    var mutedKeywords: [String] = []
    var quickReplies: [String] = WatchQOLSettings.defaultQuickReplies
    /// Active account's optional official API token (synced from active AccountProfile).
    var apiToken: String = ""
    /// Active account's optional custom HTTPS JSON feed URL (synced from active AccountProfile).
    var customFeedURL: String = ""
    /// Whether the fallback web session keeps login cookies for non-ephemeral accounts.
    var staySignedInWeb: Bool = true

    var hasLiveNativeSource: Bool {
        !apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !customFeedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        viewStyle = try c.decodeIfPresent(FeedViewStyle.self, forKey: .viewStyle) ?? .bigCard
        textSize = try c.decodeIfPresent(FeedTextSize.self, forKey: .textSize) ?? .regular
        sortOrder = try c.decodeIfPresent(FeedSortOrder.self, forKey: .sortOrder) ?? .hot
        mediaQuality = try c.decodeIfPresent(MediaQualityMode.self, forKey: .mediaQuality) ?? .auto
        autoPlayVideos = try c.decodeIfPresent(Bool.self, forKey: .autoPlayVideos) ?? true
        mutedByDefault = try c.decodeIfPresent(Bool.self, forKey: .mutedByDefault) ?? true
        mediaOnly = try c.decodeIfPresent(Bool.self, forKey: .mediaOnly) ?? false
        hideReposts = try c.decodeIfPresent(Bool.self, forKey: .hideReposts) ?? false
        hapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
        mutedKeywords = try c.decodeIfPresent([String].self, forKey: .mutedKeywords) ?? []
        let decodedReplies = try c.decodeIfPresent([String].self, forKey: .quickReplies) ?? Self.defaultQuickReplies
        quickReplies = decodedReplies.isEmpty ? Self.defaultQuickReplies : decodedReplies
        apiToken = try c.decodeIfPresent(String.self, forKey: .apiToken) ?? ""
        customFeedURL = try c.decodeIfPresent(String.self, forKey: .customFeedURL) ?? ""
        staySignedInWeb = try c.decodeIfPresent(Bool.self, forKey: .staySignedInWeb) ?? true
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

struct FeedPage {
    let posts: [SocialPost]
    let nextCursor: String?
}

struct ConnectionTestResult {
    let ok: Bool
    let summary: String
    let latencyMs: Int
}

/// Synced via WatchConnectivity. Device-local searches are intentionally EXCLUDED so iPhone & Watch searches remain 100% separate.
struct SyncPayload: Codable {
    var settings: WatchQOLSettings
    var channels: [FeedChannel]
    var savedPosts: [SocialPost]?
    var accounts: [AccountProfile]?
    var activeAccountID: UUID?
    var updatedAt: Date?

    init(
        settings: WatchQOLSettings,
        channels: [FeedChannel],
        savedPosts: [SocialPost]? = nil,
        accounts: [AccountProfile]? = nil,
        activeAccountID: UUID? = nil,
        updatedAt: Date? = Date()
    ) {
        self.settings = settings
        self.channels = channels
        self.savedPosts = savedPosts
        self.accounts = accounts
        self.activeAccountID = activeAccountID
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        settings = try c.decodeIfPresent(WatchQOLSettings.self, forKey: .settings) ?? WatchQOLSettings()
        channels = try c.decodeIfPresent([FeedChannel].self, forKey: .channels) ?? []
        savedPosts = try c.decodeIfPresent([SocialPost].self, forKey: .savedPosts)
        accounts = try c.decodeIfPresent([AccountProfile].self, forKey: .accounts)
        activeAccountID = try c.decodeIfPresent(UUID.self, forKey: .activeAccountID)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
    }
}

extension String {
    var unescapingHTMLEntities: String {
        guard contains("&") else { return self }
        return self
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }
}

extension Color {
    init(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)
        let r = Double((rgb & 0xFF0000) >> 16) / 255.0
        let g = Double((rgb & 0x00FF00) >> 8) / 255.0
        let b = Double(rgb & 0x0000FF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
