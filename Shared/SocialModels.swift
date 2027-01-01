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

enum WatchLaunchMode: String, Codable, CaseIterable, Identifiable {
    case nativeCards = "nativeCards"
    case liveWeb = "liveWeb"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .nativeCards: return "Native OLED Cards"
        case .liveWeb: return "Instant Free Live Web"
        }
    }
}

enum AppAccentPreset: String, Codable, CaseIterable, Identifiable {
    case platform = "platform"
    case sky = "sky"
    case orange = "orange"
    case emerald = "emerald"
    case purple = "purple"
    case amber = "amber"
    case monochrome = "monochrome"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .platform: return "Default"
        case .sky: return "Sky Blue"
        case .orange: return "Sunset"
        case .emerald: return "Emerald"
        case .purple: return "Violet"
        case .amber: return "Amber"
        case .monochrome: return "OLED White"
        }
    }

    var color: Color {
        switch self {
        case .platform: return AppBrand.accentColor
        case .sky: return Color(red: 0.11, green: 0.61, blue: 0.94)
        case .orange: return Color(red: 1.0, green: 0.27, blue: 0.0)
        case .emerald: return Color(red: 0.06, green: 0.73, blue: 0.51)
        case .purple: return Color(red: 0.66, green: 0.33, blue: 0.97)
        case .amber: return Color(red: 0.96, green: 0.62, blue: 0.04)
        case .monochrome: return Color(white: 0.92)
        }
    }

    /// Foreground text color on top of filled accent pills/buttons for crisp contrast.
    var foregroundOnAccent: Color {
        self == .monochrome ? .black : .white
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
            return "Live Feed URL"
        }
        if !apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Live API"
        }
        return ephemeralWebSession ? "Private Web" : "Free Web"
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
    var accentPreset: AppAccentPreset = .platform
    var launchMode: WatchLaunchMode = .nativeCards
    var autoPlayVideos: Bool = true
    var mutedByDefault: Bool = true
    var mediaOnly: Bool = false
    var hideReposts: Bool = false
    var hideReadPosts: Bool = false
    var blurSensitiveMedia: Bool = true
    var hapticsEnabled: Bool = true
    var mutedKeywords: [String] = []
    var quickReplies: [String] = WatchQOLSettings.defaultQuickReplies
    /// Active account's optional official API token (synced from active AccountProfile).
    var apiToken: String = ""
    /// Active account's optional free RSS / Atom / JSON Feed 1.1 / SocialPost JSON URL.
    var customFeedURL: String = ""
    /// Whether the fallback web session keeps login cookies for non-ephemeral accounts.
    var staySignedInWeb: Bool = true

    var resolvedAccent: Color { accentPreset.color }
    var resolvedAccentForeground: Color { accentPreset.foregroundOnAccent }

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
        accentPreset = try c.decodeIfPresent(AppAccentPreset.self, forKey: .accentPreset) ?? .platform
        launchMode = try c.decodeIfPresent(WatchLaunchMode.self, forKey: .launchMode) ?? .nativeCards
        autoPlayVideos = try c.decodeIfPresent(Bool.self, forKey: .autoPlayVideos) ?? true
        mutedByDefault = try c.decodeIfPresent(Bool.self, forKey: .mutedByDefault) ?? true
        mediaOnly = try c.decodeIfPresent(Bool.self, forKey: .mediaOnly) ?? false
        hideReposts = try c.decodeIfPresent(Bool.self, forKey: .hideReposts) ?? false
        hideReadPosts = try c.decodeIfPresent(Bool.self, forKey: .hideReadPosts) ?? false
        blurSensitiveMedia = try c.decodeIfPresent(Bool.self, forKey: .blurSensitiveMedia) ?? true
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
    var isLiked: Bool

    init(
        id: String = UUID().uuidString,
        author: String,
        handle: String,
        text: String,
        relativeTime: String = "now",
        score: Int = 1,
        depth: Int = 0,
        isLiked: Bool = false
    ) {
        self.id = id
        self.author = author
        self.handle = handle
        self.text = text
        self.relativeTime = relativeTime
        self.score = score
        self.depth = depth
        self.isLiked = isLiked
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? "User"
        handle = try c.decodeIfPresent(String.self, forKey: .handle) ?? author
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        relativeTime = try c.decodeIfPresent(String.self, forKey: .relativeTime) ?? "now"
        score = try c.decodeIfPresent(Int.self, forKey: .score) ?? 0
        depth = try c.decodeIfPresent(Int.self, forKey: .depth) ?? 0
        isLiked = try c.decodeIfPresent(Bool.self, forKey: .isLiked) ?? false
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
    var mediaGalleryURLStrings: [String]
    var videoURLString: String?
    var videoDurationLabel: String?
    var externalLinkURLString: String?
    var externalLinkDomain: String?
    var flairText: String?
    var isSpoiler: Bool
    var isNSFW: Bool
    var isPinned: Bool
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

    init(
        id: String,
        author: String,
        handle: String,
        isVerified: Bool = false,
        avatarInitials: String,
        avatarColorHex: String,
        community: String? = nil,
        relativeTime: String = "now",
        title: String? = nil,
        body: String,
        imageURLString: String? = nil,
        mediaGalleryURLStrings: [String] = [],
        videoURLString: String? = nil,
        videoDurationLabel: String? = nil,
        externalLinkURLString: String? = nil,
        externalLinkDomain: String? = nil,
        flairText: String? = nil,
        isSpoiler: Bool = false,
        isNSFW: Bool = false,
        isPinned: Bool = false,
        webURLString: String,
        likeCount: Int = 0,
        commentCount: Int = 0,
        repostCount: Int = 0,
        isLiked: Bool = false,
        isDownvoted: Bool = false,
        isReposted: Bool = false,
        isBookmarked: Bool = false,
        isRepostItem: Bool = false,
        comments: [SocialComment] = []
    ) {
        self.id = id
        self.author = author
        self.handle = handle
        self.isVerified = isVerified
        self.avatarInitials = avatarInitials
        self.avatarColorHex = avatarColorHex
        self.community = community
        self.relativeTime = relativeTime
        self.title = title
        self.body = body
        self.imageURLString = imageURLString
        self.mediaGalleryURLStrings = mediaGalleryURLStrings
        self.videoURLString = videoURLString
        self.videoDurationLabel = videoDurationLabel
        self.externalLinkURLString = externalLinkURLString
        self.externalLinkDomain = externalLinkDomain
        self.flairText = flairText
        self.isSpoiler = isSpoiler
        self.isNSFW = isNSFW
        self.isPinned = isPinned
        self.webURLString = webURLString
        self.likeCount = likeCount
        self.commentCount = commentCount
        self.repostCount = repostCount
        self.isLiked = isLiked
        self.isDownvoted = isDownvoted
        self.isReposted = isReposted
        self.isBookmarked = isBookmarked
        self.isRepostItem = isRepostItem
        self.comments = comments
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? "User"
        handle = try c.decodeIfPresent(String.self, forKey: .handle) ?? author
        isVerified = try c.decodeIfPresent(Bool.self, forKey: .isVerified) ?? false
        avatarInitials = try c.decodeIfPresent(String.self, forKey: .avatarInitials) ?? String(author.prefix(2)).uppercased()
        avatarColorHex = try c.decodeIfPresent(String.self, forKey: .avatarColorHex) ?? "1d9bf0"
        community = try c.decodeIfPresent(String.self, forKey: .community)
        relativeTime = try c.decodeIfPresent(String.self, forKey: .relativeTime) ?? "now"
        title = try c.decodeIfPresent(String.self, forKey: .title)
        body = try c.decodeIfPresent(String.self, forKey: .body) ?? ""
        imageURLString = try c.decodeIfPresent(String.self, forKey: .imageURLString)
        mediaGalleryURLStrings = try c.decodeIfPresent([String].self, forKey: .mediaGalleryURLStrings) ?? []
        videoURLString = try c.decodeIfPresent(String.self, forKey: .videoURLString)
        videoDurationLabel = try c.decodeIfPresent(String.self, forKey: .videoDurationLabel)
        externalLinkURLString = try c.decodeIfPresent(String.self, forKey: .externalLinkURLString)
        externalLinkDomain = try c.decodeIfPresent(String.self, forKey: .externalLinkDomain)
        flairText = try c.decodeIfPresent(String.self, forKey: .flairText)
        isSpoiler = try c.decodeIfPresent(Bool.self, forKey: .isSpoiler) ?? false
        isNSFW = try c.decodeIfPresent(Bool.self, forKey: .isNSFW) ?? false
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        webURLString = try c.decodeIfPresent(String.self, forKey: .webURLString) ?? AppBrand.primaryWebURLString
        likeCount = try c.decodeIfPresent(Int.self, forKey: .likeCount) ?? 0
        commentCount = try c.decodeIfPresent(Int.self, forKey: .commentCount) ?? 0
        repostCount = try c.decodeIfPresent(Int.self, forKey: .repostCount) ?? 0
        isLiked = try c.decodeIfPresent(Bool.self, forKey: .isLiked) ?? false
        isDownvoted = try c.decodeIfPresent(Bool.self, forKey: .isDownvoted) ?? false
        isReposted = try c.decodeIfPresent(Bool.self, forKey: .isReposted) ?? false
        isBookmarked = try c.decodeIfPresent(Bool.self, forKey: .isBookmarked) ?? false
        isRepostItem = try c.decodeIfPresent(Bool.self, forKey: .isRepostItem) ?? false
        comments = try c.decodeIfPresent([SocialComment].self, forKey: .comments) ?? []
    }

    var imageURL: URL? { imageURLString.flatMap(URL.init(string:)) }
    var videoURL: URL? { videoURLString.flatMap(URL.init(string:)) }
    var webURL: URL? { URL(string: webURLString) }
    var externalLinkURL: URL? { externalLinkURLString.flatMap(URL.init(string:)) }

    var allImageURLs: [URL] {
        var urls: [URL] = []
        var seen = Set<String>()
        for raw in mediaGalleryURLStrings {
            if seen.insert(raw).inserted, let url = URL(string: raw) {
                urls.append(url)
            }
        }
        if let single = imageURLString, seen.insert(single).inserted, let url = URL(string: single) {
            if urls.isEmpty {
                urls.append(url)
            }
        }
        return urls
    }

    var hasMedia: Bool { videoURL != nil || !allImageURLs.isEmpty }
    var isSensitive: Bool { isSpoiler || isNSFW }

    var speakableSummary: String {
        var parts: [String] = []
        if let community, !community.isEmpty {
            parts.append("From \(community).")
        } else {
            parts.append("From \(author).")
        }
        if let title, !title.isEmpty {
            parts.append(title)
        }
        if !body.isEmpty && body != title {
            parts.append(body)
        }
        return parts.joined(separator: " ")
    }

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
    var queuedPosts: [SocialPost]?
    var accounts: [AccountProfile]?
    var activeAccountID: UUID?
    var updatedAt: Date?

    init(
        settings: WatchQOLSettings,
        channels: [FeedChannel],
        savedPosts: [SocialPost]? = nil,
        queuedPosts: [SocialPost]? = nil,
        accounts: [AccountProfile]? = nil,
        activeAccountID: UUID? = nil,
        updatedAt: Date? = Date()
    ) {
        self.settings = settings
        self.channels = channels
        self.savedPosts = savedPosts
        self.queuedPosts = queuedPosts
        self.accounts = accounts
        self.activeAccountID = activeAccountID
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        settings = try c.decodeIfPresent(WatchQOLSettings.self, forKey: .settings) ?? WatchQOLSettings()
        channels = try c.decodeIfPresent([FeedChannel].self, forKey: .channels) ?? []
        savedPosts = try c.decodeIfPresent([SocialPost].self, forKey: .savedPosts)
        queuedPosts = try c.decodeIfPresent([SocialPost].self, forKey: .queuedPosts)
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
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&ndash;", with: "–")
    }

    var strippingHTMLTags: String {
        replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .unescapingHTMLEntities
            .trimmingCharacters(in: .whitespacesAndNewlines)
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
