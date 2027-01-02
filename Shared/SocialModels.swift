import Foundation
import SwiftUI

enum FeedViewStyle: String, Codable, CaseIterable, Identifiable {
    case bigCard, compact
    var id: String { rawValue }
    var label: String { self == .bigCard ? "Big Cards" : "Compact" }
}

enum FeedTextSize: String, Codable, CaseIterable, Identifiable {
    case compact, regular, large
    var id: String { rawValue }
    var label: String {
        switch self {
        case .compact: "Small"
        case .regular: "Medium"
        case .large: "Large"
        }
    }
}

enum FeedSortOrder: String, Codable, CaseIterable, Identifiable {
    case hot, new, top, rising
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum MediaQualityMode: String, Codable, CaseIterable, Identifiable {
    case auto, dataSaver
    var id: String { rawValue }
    var label: String { self == .auto ? "Auto (Crisp)" : "Data Saver" }
    var cardImageMaxPixels: CGFloat { self == .auto ? 480 : 300 }
    var preferredVideoPeakBitRate: Double { self == .auto ? 850_000 : 350_000 }
}

enum WatchLaunchMode: String, Codable, CaseIterable, Identifiable {
    case nativeCards, liveWeb
    var id: String { rawValue }
    var label: String { self == .nativeCards ? "Native Feed (Recommended)" : "Live Web Sheet" }
}

struct NativeSignInResult {
    let label: String
    let handle: String
    let accessToken: String
    let refreshToken: String
    let accountDID: String
    let instanceHost: String
}

enum AppAccentPreset: String, Codable, CaseIterable, Identifiable {
    case platform, sky, orange, emerald, purple, amber, monochrome
    var id: String { rawValue }

    var label: String {
        switch self {
        case .platform: "Default"
        case .sky: "Sky Blue"
        case .orange: "Sunset"
        case .emerald: "Emerald"
        case .purple: "Violet"
        case .amber: "Amber"
        case .monochrome: "OLED White"
        }
    }

    var color: Color {
        switch self {
        case .platform: AppBrand.accentColor
        case .sky: Color(red: 0.11, green: 0.61, blue: 0.94)
        case .orange: Color(red: 1.0, green: 0.27, blue: 0.0)
        case .emerald: Color(red: 0.06, green: 0.73, blue: 0.51)
        case .purple: Color(red: 0.66, green: 0.33, blue: 0.97)
        case .amber: Color(red: 0.96, green: 0.62, blue: 0.04)
        case .monochrome: Color(white: 0.92)
        }
    }

    /// Foreground text color on filled accent pills/buttons for crisp contrast.
    var foregroundOnAccent: Color { self == .monochrome ? .black : .white }
}

struct AccountProfile: Identifiable, Codable, Equatable, Hashable {
    static let paletteHexes = ["1d9bf0", "ff4500", "a855f7", "22c55e", "ec4899", "f59e0b", "64748b"]

    var id: UUID = UUID()
    var label: String
    var handle: String
    var colorHex: String
    var apiToken: String = ""
    var refreshToken: String = ""
    var accountDID: String = ""
    var instanceHost: String = ""
    var customFeedURL: String = ""
    /// Isolates Live Web in an ephemeral session so cookies never persist or mix.
    var ephemeralWebSession: Bool = false
    /// True when the paired iPhone has an active signed-in session cookie for this account.
    var isWebSignedIn: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, label, handle, colorHex, apiToken, refreshToken, accountDID, instanceHost, customFeedURL, ephemeralWebSession, isWebSignedIn
    }

    var badgeInitial: String {
        let source = handle.trimmed.isEmpty ? label.trimmed : handle.trimmed.replacingOccurrences(of: "u/", with: "").replacingOccurrences(of: "@", with: "")
        return source.first.map { String($0).uppercased() } ?? "A"
    }

    var isSignedInAccount: Bool { isWebSignedIn || !apiToken.trimmed.isEmpty }
    var hasLiveNativeSource: Bool { true }

    var displaySubtitle: String {
        handle.trimmed.isEmpty ? modeLabel : handle
    }

    var modeLabel: String {
        if isWebSignedIn { return "Signed In" }
        if !customFeedURL.trimmed.isEmpty { return "Custom Feed" }
        return ephemeralWebSession ? "Private" : "Tap to Sign In"
    }
}

extension AccountProfile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.val(.id, UUID())
        label = try c.val(.label, AppBrand.platformName)
        handle = try c.val(.handle, "")
        colorHex = try c.val(.colorHex, AppBrand.isMicroblog ? "1d9bf0" : "ff4500")
        apiToken = try c.val(.apiToken, "")
        refreshToken = try c.val(.refreshToken, "")
        accountDID = try c.val(.accountDID, "")
        instanceHost = try c.val(.instanceHost, "")
        customFeedURL = try c.val(.customFeedURL, "")
        ephemeralWebSession = try c.val(.ephemeralWebSession, false)
        isWebSignedIn = try c.val(.isWebSignedIn, false)
    }
}

struct DeviceSearchEntry: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var query: String
    var createdAt: Date = Date()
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
    /// Active account's optional bearer token for custom feeds.
    var apiToken: String = ""
    /// Reserved for optional custom feed token refresh.
    var refreshToken: String = ""
    /// Reserved for optional custom feed identity.
    var accountDID: String = ""
    /// Reserved for optional custom feed host.
    var instanceHost: String = ""
    /// Active account's optional RSS / Atom / JSON Feed 1.1 URL.
    var customFeedURL: String = ""
    /// Keeps login cookies in Live Web mode for non-ephemeral accounts.
    var staySignedInWeb: Bool = true
    /// Optional auto-open of external web Safari view on launch (off by default — native feed displays in-app).
    var autoOpenSafariOnLaunch: Bool = false

    enum CodingKeys: String, CodingKey {
        case viewStyle, textSize, sortOrder, mediaQuality, accentPreset, launchMode
        case autoPlayVideos, mutedByDefault, mediaOnly, hideReposts, hideReadPosts
        case blurSensitiveMedia, hapticsEnabled, mutedKeywords, quickReplies
        case apiToken, refreshToken, accountDID, instanceHost, customFeedURL, staySignedInWeb, autoOpenSafariOnLaunch
    }

    var resolvedAccent: Color { accentPreset.color }
    var resolvedAccentForeground: Color { accentPreset.foregroundOnAccent }
    var hasLiveNativeSource: Bool { true }
    var isAuthenticated: Bool { !apiToken.trimmed.isEmpty }
}

extension WatchQOLSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        viewStyle = try c.val(.viewStyle, .bigCard)
        textSize = try c.val(.textSize, .regular)
        sortOrder = try c.val(.sortOrder, .hot)
        mediaQuality = try c.val(.mediaQuality, .auto)
        accentPreset = try c.val(.accentPreset, .platform)
        launchMode = try c.val(.launchMode, .nativeCards)
        autoPlayVideos = try c.val(.autoPlayVideos, true)
        mutedByDefault = try c.val(.mutedByDefault, true)
        mediaOnly = try c.val(.mediaOnly, false)
        hideReposts = try c.val(.hideReposts, false)
        hideReadPosts = try c.val(.hideReadPosts, false)
        blurSensitiveMedia = try c.val(.blurSensitiveMedia, true)
        hapticsEnabled = try c.val(.hapticsEnabled, true)
        mutedKeywords = try c.val(.mutedKeywords, [])
        let replies = try c.val(.quickReplies, Self.defaultQuickReplies)
        quickReplies = replies.isEmpty ? Self.defaultQuickReplies : replies
        apiToken = try c.val(.apiToken, "")
        refreshToken = try c.val(.refreshToken, "")
        accountDID = try c.val(.accountDID, "")
        instanceHost = try c.val(.instanceHost, "")
        customFeedURL = try c.val(.customFeedURL, "")
        staySignedInWeb = try c.val(.staySignedInWeb, true)
        autoOpenSafariOnLaunch = try c.val(.autoOpenSafariOnLaunch, false)
    }
}

struct FeedChannel: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var title: String
    var query: String
    var webURLString: String
    var symbolName: String = "sparkles"

    var webURL: URL? { URL(string: webURLString) }
}

struct SocialComment: Identifiable, Codable, Equatable, Hashable {
    var id: String = UUID().uuidString
    var author: String
    var handle: String
    var text: String
    var relativeTime: String = "now"
    var score: Int = 1
    var depth: Int = 0
    var isLiked: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, author, handle, text, relativeTime, score, depth, isLiked
    }
}

extension SocialComment {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.val(.id, UUID().uuidString)
        author = try c.val(.author, "User")
        handle = try c.val(.handle, author)
        text = try c.val(.text, "")
        relativeTime = try c.val(.relativeTime, "now")
        score = try c.val(.score, 0)
        depth = try c.val(.depth, 0)
        isLiked = try c.val(.isLiked, false)
    }
}

struct SocialPost: Identifiable, Codable, Equatable, Hashable {
    var id: String
    var author: String
    var handle: String
    var isVerified: Bool = false
    var avatarInitials: String
    var avatarColorHex: String
    var community: String? = nil
    var relativeTime: String = "now"
    var title: String? = nil
    var body: String
    var imageURLString: String? = nil
    var mediaGalleryURLStrings: [String] = []
    var videoURLString: String? = nil
    var videoDurationLabel: String? = nil
    var externalLinkURLString: String? = nil
    var externalLinkDomain: String? = nil
    var flairText: String? = nil
    var isSpoiler: Bool = false
    var isNSFW: Bool = false
    var isPinned: Bool = false
    var webURLString: String
    var likeCount: Int = 0
    var commentCount: Int = 0
    var repostCount: Int = 0
    var isLiked: Bool = false
    var isDownvoted: Bool = false
    var isReposted: Bool = false
    var isBookmarked: Bool = false
    var isRepostItem: Bool = false
    var comments: [SocialComment] = []
    var remoteCID: String? = nil
    var viewerLikeURI: String? = nil
    var viewerRepostURI: String? = nil
    var sourceKind: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, author, handle, isVerified, avatarInitials, avatarColorHex, community, relativeTime
        case title, body, imageURLString, mediaGalleryURLStrings, videoURLString, videoDurationLabel
        case externalLinkURLString, externalLinkDomain, flairText, isSpoiler, isNSFW, isPinned
        case webURLString, likeCount, commentCount, repostCount, isLiked, isDownvoted, isReposted
        case isBookmarked, isRepostItem, comments, remoteCID, viewerLikeURI, viewerRepostURI, sourceKind
    }

    var imageURL: URL? { imageURLString.flatMap(URL.init(string:)) }
    var videoURL: URL? { videoURLString.flatMap(URL.init(string:)) }
    var webURL: URL? { URL(string: webURLString) }
    var externalLinkURL: URL? { externalLinkURLString.flatMap(URL.init(string:)) }

    var allImageURLs: [URL] {
        var seen = Set<String>()
        let gallery = mediaGalleryURLStrings.compactMap { raw in
            seen.insert(raw).inserted ? URL(string: raw) : nil
        }
        return gallery.isEmpty ? (imageURL.map { [$0] } ?? []) : gallery
    }

    var hasMedia: Bool { videoURL != nil || !allImageURLs.isEmpty }
    var isSensitive: Bool { isSpoiler || isNSFW }

    var speakableSummary: String {
        var parts = [community.flatMap { $0.isEmpty ? nil : "From \($0)." } ?? "From \(author)."]
        if let title, !title.isEmpty { parts.append(title) }
        if !body.isEmpty && body != title { parts.append(body) }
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

extension SocialPost {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.val(.id, UUID().uuidString)
        author = try c.val(.author, "User")
        handle = try c.val(.handle, author)
        isVerified = try c.val(.isVerified, false)
        avatarInitials = try c.val(.avatarInitials, String(author.prefix(2)).uppercased())
        avatarColorHex = try c.val(.avatarColorHex, "1d9bf0")
        community = try c.decodeIfPresent(String.self, forKey: .community)
        relativeTime = try c.val(.relativeTime, "now")
        title = try c.decodeIfPresent(String.self, forKey: .title)
        body = try c.val(.body, "")
        imageURLString = try c.decodeIfPresent(String.self, forKey: .imageURLString)
        mediaGalleryURLStrings = try c.val(.mediaGalleryURLStrings, [])
        videoURLString = try c.decodeIfPresent(String.self, forKey: .videoURLString)
        videoDurationLabel = try c.decodeIfPresent(String.self, forKey: .videoDurationLabel)
        externalLinkURLString = try c.decodeIfPresent(String.self, forKey: .externalLinkURLString)
        externalLinkDomain = try c.decodeIfPresent(String.self, forKey: .externalLinkDomain)
        flairText = try c.decodeIfPresent(String.self, forKey: .flairText)
        isSpoiler = try c.val(.isSpoiler, false)
        isNSFW = try c.val(.isNSFW, false)
        isPinned = try c.val(.isPinned, false)
        webURLString = try c.val(.webURLString, AppBrand.primaryWebURLString)
        likeCount = try c.val(.likeCount, 0)
        commentCount = try c.val(.commentCount, 0)
        repostCount = try c.val(.repostCount, 0)
        isLiked = try c.val(.isLiked, false)
        isDownvoted = try c.val(.isDownvoted, false)
        isReposted = try c.val(.isReposted, false)
        isBookmarked = try c.val(.isBookmarked, false)
        isRepostItem = try c.val(.isRepostItem, false)
        comments = try c.val(.comments, [])
        remoteCID = try c.decodeIfPresent(String.self, forKey: .remoteCID)
        viewerLikeURI = try c.decodeIfPresent(String.self, forKey: .viewerLikeURI)
        viewerRepostURI = try c.decodeIfPresent(String.self, forKey: .viewerRepostURI)
        sourceKind = try c.decodeIfPresent(String.self, forKey: .sourceKind)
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

/// Synced via WatchConnectivity and JSON backups. Device-local searches are strictly EXCLUDED.
struct SyncPayload: Codable {
    var settings: WatchQOLSettings
    var channels: [FeedChannel]
    var savedPosts: [SocialPost]? = nil
    var queuedPosts: [SocialPost]? = nil
    var syncedFeedPosts: [SocialPost]? = nil
    var syncedFeedChannelTitle: String? = nil
    var isWebSignedIn: Bool? = nil
    var accounts: [AccountProfile]? = nil
    var activeAccountID: UUID? = nil
    var updatedAt: Date? = Date()

    enum CodingKeys: String, CodingKey {
        case settings, channels, savedPosts, queuedPosts, syncedFeedPosts, syncedFeedChannelTitle, isWebSignedIn, accounts, activeAccountID, updatedAt
    }
}

extension SyncPayload {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        settings = try c.val(.settings, WatchQOLSettings())
        channels = try c.val(.channels, [])
        savedPosts = try c.decodeIfPresent([SocialPost].self, forKey: .savedPosts)
        queuedPosts = try c.decodeIfPresent([SocialPost].self, forKey: .queuedPosts)
        syncedFeedPosts = try c.decodeIfPresent([SocialPost].self, forKey: .syncedFeedPosts)
        syncedFeedChannelTitle = try c.decodeIfPresent(String.self, forKey: .syncedFeedChannelTitle)
        isWebSignedIn = try c.decodeIfPresent(Bool.self, forKey: .isWebSignedIn)
        accounts = try c.decodeIfPresent([AccountProfile].self, forKey: .accounts)
        activeAccountID = try c.decodeIfPresent(UUID.self, forKey: .activeAccountID)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
    }
}

enum WatchBridgeCommandKind: String, Codable {
    case fetchFeed
    case fetchComments
    case search
    case performAction
}

enum WatchBridgeInteraction: String, Codable {
    case like
    case unlike
    case downvote
    case repost
    case bookmark
    case reply
    case compose
}

struct WatchBridgeRequest: Codable {
    var kind: WatchBridgeCommandKind
    var urlString: String? = nil
    var query: String? = nil
    var channelQuery: String? = nil
    var interaction: WatchBridgeInteraction? = nil
    var text: String? = nil
    var destination: String? = nil
    var accountID: UUID? = nil
}

struct WatchBridgeResponse: Codable {
    var ok: Bool
    var signedIn: Bool = false
    var handle: String? = nil
    var message: String? = nil
    var posts: [SocialPost]? = nil
    var comments: [SocialComment]? = nil
}

private extension KeyedDecodingContainer {
    func val<T: Decodable>(_ key: Key, _ fallback: T) throws -> T {
        try decodeIfPresent(T.self, forKey: key) ?? fallback
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    private static let htmlEntityRegex = try? NSRegularExpression(pattern: #"&(?:#[xX]([0-9A-Fa-f]+)|#(\d+)|([a-zA-Z]+));"#)
    private static let namedHTMLEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "mdash": "—", "ndash": "–", "hellip": "…", "rsquo": "’", "lsquo": "‘",
        "rdquo": "”", "ldquo": "“", "middot": "·", "bull": "•", "prime": "′", "deg": "°"
    ]

    var unescapingHTMLEntities: String {
        guard contains("&"), let regex = Self.htmlEntityRegex else { return self }
        let mutable = NSMutableString(string: self)
        let matches = regex.matches(in: self, range: NSRange(location: 0, length: mutable.length))
        for match in matches.reversed() {
            var replacement: String?
            if match.range(at: 1).location != NSNotFound,
               let code = UInt32(mutable.substring(with: match.range(at: 1)), radix: 16),
               let scalar = UnicodeScalar(code) {
                replacement = String(scalar)
            } else if match.range(at: 2).location != NSNotFound,
                      let code = UInt32(mutable.substring(with: match.range(at: 2))),
                      let scalar = UnicodeScalar(code) {
                replacement = String(scalar)
            } else if match.range(at: 3).location != NSNotFound {
                replacement = Self.namedHTMLEntities[mutable.substring(with: match.range(at: 3)).lowercased()]
            }
            if let replacement {
                mutable.replaceCharacters(in: match.range, with: replacement)
            }
        }
        return mutable as String
    }

    var strippingHTMLTags: String {
        replacingOccurrences(of: #"<(script|style|noscript)[^>]*>[\s\S]*?</\1>"#, with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<!--[\s\S]*?-->"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
            .unescapingHTMLEntities
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmed
    }
}

extension Color {
    init(hex: String) {
        var cleaned = hex.trimmed
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)
        self.init(
            red: Double((rgb & 0xFF0000) >> 16) / 255.0,
            green: Double((rgb & 0x00FF00) >> 8) / 255.0,
            blue: Double(rgb & 0x0000FF) / 255.0
        )
    }
}
