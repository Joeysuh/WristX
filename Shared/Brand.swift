import Foundation
import SwiftUI

enum AppBrand {
    static let appName = "WristX"
    static let platformName = "X"
    static let isMicroblog = true
    static let storagePrefix = "wristx.v7"
    static let callbackScheme = "wristx"
    static let primaryWebURLString = "https://x.com/home"
    static let loginWebURLString = "https://x.com/i/flow/login"
    static let composeBlankURLString = "https://x.com/compose/post"
    static let accentColor = Color(red: 0.11, green: 0.61, blue: 0.94)
    static let inputPlaceholder = "@handle, #topic, search, or RSS URL"
    static let inputHint = "e.g. @elonmusk, #applewatch, AI news, or RSS URL"
    static let apiTokenTitle = "Optional RSS / Custom Feed Token"
    static let apiTokenPlaceholder = "Optional bearer token"
    static let apiSetupHint = "Sign in to X on the Feed tab — your real For You, Following, and pinned X feeds sync automatically to Apple Watch. You can also add any RSS / Atom / JSON feed URL."

    static let defaultAccounts: [AccountProfile] = []
    static let legacyPlaceholderAccountLabels: Set<String> = ["X Account", "Reddit Account"]

    static let defaultChannels: [FeedChannel] = [
        FeedChannel(
            title: "For You",
            query: "x:foryou",
            webURLString: "https://x.com/home",
            symbolName: "sparkles"
        ),
        FeedChannel(
            title: "Following",
            query: "x:following",
            webURLString: "https://x.com/home",
            symbolName: "house.fill"
        ),
        FeedChannel(
            title: "Explore",
            query: "x:explore",
            webURLString: "https://x.com/explore",
            symbolName: "flame.fill"
        ),
        FeedChannel(
            title: "Notifications",
            query: "x:notifications",
            webURLString: "https://x.com/notifications",
            symbolName: "bell.fill"
        ),
        FeedChannel(
            title: "Bookmarks",
            query: "x:bookmarks",
            webURLString: "https://x.com/i/bookmarks",
            symbolName: "bookmark.fill"
        )
    ]

    static func searchWebURL(query: String) -> URL? {
        let trimmed = query.trimmed
        guard !trimmed.isEmpty else { return URL(string: "https://x.com/explore") }
        var comps = URLComponents(string: "https://x.com/search")
        comps?.queryItems = [
            URLQueryItem(name: "q", value: trimmed),
            URLQueryItem(name: "src", value: "typed_query"),
            URLQueryItem(name: "f", value: "live")
        ]
        return comps?.url
    }

    static func webURL(for channel: FeedChannel, sortOrder: FeedSortOrder) -> URL? {
        if channel.query.hasPrefix("rss:") { return nil }
        return channel.webURL ?? URL(string: primaryWebURLString)
    }

    static func parseChannelInput(_ raw: String) -> FeedChannel? {
        let trimmed = raw.trimmed
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            guard let url = URL(string: trimmed), let host = url.host else { return nil }
            let lowerHost = host.lowercased()
            if lowerHost == "x.com" || lowerHost.hasSuffix(".x.com") || lowerHost == "twitter.com" || lowerHost.hasSuffix(".twitter.com") {
                let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let label = path.isEmpty ? "Home" : (path.contains("/") ? path : "@\(path)")
                return FeedChannel(title: label, query: trimmed, webURLString: trimmed, symbolName: "person.fill")
            }
            let label = url.path.count > 1 ? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) : host
            return FeedChannel(title: label, query: "rss:\(trimmed)", webURLString: trimmed, symbolName: "dot.radiowaves.up.forward")
        }
        if trimmed.hasPrefix("@") {
            let handle = String(trimmed.dropFirst()).filter { $0.isLetter || $0.isNumber || $0 == "_" }
            guard !handle.isEmpty else { return nil }
            return FeedChannel(
                title: "@\(handle)",
                query: "@\(handle)",
                webURLString: "https://x.com/\(handle)",
                symbolName: "person.fill"
            )
        }
        guard let searchURL = searchWebURL(query: trimmed)?.absoluteString else { return nil }
        return FeedChannel(title: trimmed, query: trimmed, webURLString: searchURL, symbolName: "magnifyingglass")
    }

    static func composeWebURL(text: String, destination: String) -> URL? {
        let trimmed = text.trimmed
        guard !trimmed.isEmpty else { return URL(string: composeBlankURLString) }
        var comps = URLComponents(string: "https://x.com/intent/tweet")
        comps?.queryItems = [URLQueryItem(name: "text", value: trimmed)]
        return comps?.url
    }
}
