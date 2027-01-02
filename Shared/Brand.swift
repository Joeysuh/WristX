import Foundation
import SwiftUI

enum AppBrand {
    static let appName = "WristX"
    static let platformName = "Bluesky"
    static let isMicroblog = true
    static let storagePrefix = "wristx.v6"
    static let callbackScheme = "wristx"
    static let primaryWebURLString = "https://bsky.app"
    static let loginWebURLString = "https://bsky.app"
    static let composeBlankURLString = "https://bsky.app"
    static let defaultInstanceHost = "https://bsky.social"
    static let supportsTOTP = false
    static let accentColor = Color(red: 0.11, green: 0.61, blue: 0.94)
    static let inputPlaceholder = "@handle.bsky.social, #topic, or RSS URL"
    static let inputHint = "e.g. @bsky.app, @nasa.bsky.social, #applewatch, or RSS URL"
    static let loginIdentifierLabel = "Handle or Email (e.g. you.bsky.social)"
    static let loginSecretLabel = "App Password or Password"
    static let loginHelpNote = "Sign in once with your free Bluesky account. Your session syncs automatically to Apple Watch for Following, Likes, Reposts, Replies, and Search."
    static let apiTokenTitle = "Bluesky Access Token (Auto-filled on Sign In)"
    static let apiTokenPlaceholder = "Optional manual token"
    static let apiSetupHint = "Browse real Bluesky feeds immediately ($0, no sign-in required). Sign in on the Accounts tab for your Following feed, Likes, Reposts, and Replies on both iPhone and Apple Watch — or paste any RSS / Atom / JSON Feed URL."

    static let defaultAccounts: [AccountProfile] = []
    static let legacyPlaceholderAccountLabels: Set<String> = ["X Account", "Reddit Account"]

    static let defaultChannels: [FeedChannel] = [
        FeedChannel(
            title: "Discover",
            query: "at://did:plc:z72i7hdynmk6r22z27h6tvur/app.bsky.feed.generator/whats-hot",
            webURLString: "https://bsky.app/profile/bsky.app/feed/whats-hot",
            symbolName: "sparkles"
        ),
        FeedChannel(
            title: "Following",
            query: "following",
            webURLString: "https://bsky.app",
            symbolName: "house.fill"
        ),
        FeedChannel(
            title: "News",
            query: "at://did:plc:kkf4naxqmweop7dv4l2iqqf5/app.bsky.feed.generator/verified-news",
            webURLString: "https://bsky.app/profile/aendra.com/feed/verified-news",
            symbolName: "newspaper.fill"
        ),
        FeedChannel(
            title: "Science",
            query: "at://did:plc:jfhpnnst6flqway4eaeqzj2a/app.bsky.feed.generator/for-science",
            webURLString: "https://bsky.app/profile/bossett.social/feed/for-science",
            symbolName: "atom"
        ),
        FeedChannel(
            title: "Art",
            query: "at://did:plc:y7crv2yh74s7qhmtx3mvbgv5/app.bsky.feed.generator/art-new",
            webURLString: "https://bsky.app/profile/bsky.art/feed/art-new",
            symbolName: "paintpalette.fill"
        )
    ]

    static func searchWebURL(query: String) -> URL? {
        let trimmed = query.trimmed
        guard !trimmed.isEmpty else { return URL(string: "https://bsky.app/search") }
        var comps = URLComponents(string: "https://bsky.app/search")
        comps?.queryItems = [URLQueryItem(name: "q", value: trimmed)]
        return comps?.url
    }

    static func parseChannelInput(_ raw: String) -> FeedChannel? {
        let trimmed = raw.trimmed
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            guard let url = URL(string: trimmed), let host = url.host else { return nil }
            let label = url.path.count > 1 ? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) : host
            return FeedChannel(title: label, query: "rss:\(trimmed)", webURLString: trimmed, symbolName: "dot.radiowaves.up.forward")
        }
        if trimmed.lowercased().hasPrefix("at://") {
            let shortName = trimmed.split(separator: "/").last.map(String.init) ?? "Feed"
            return FeedChannel(title: shortName, query: trimmed, webURLString: primaryWebURLString, symbolName: "sparkles")
        }
        if trimmed.hasPrefix("@") {
            let rawHandle = String(trimmed.dropFirst()).lowercased().filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }
            guard !rawHandle.isEmpty else { return nil }
            let fullHandle = rawHandle.contains(".") ? rawHandle : "\(rawHandle).bsky.social"
            return FeedChannel(title: "@\(fullHandle)", query: "@\(fullHandle)", webURLString: "https://bsky.app/profile/\(fullHandle)", symbolName: "person.fill")
        }
        guard let searchURL = searchWebURL(query: trimmed)?.absoluteString else { return nil }
        return FeedChannel(title: trimmed, query: trimmed, webURLString: searchURL, symbolName: "magnifyingglass")
    }

    static func composeWebURL(text: String, destination: String) -> URL? {
        let trimmed = text.trimmed
        guard !trimmed.isEmpty else { return URL(string: composeBlankURLString) }
        var comps = URLComponents(string: "https://bsky.app/intent/compose")
        comps?.queryItems = [URLQueryItem(name: "text", value: trimmed)]
        return comps?.url
    }
}
