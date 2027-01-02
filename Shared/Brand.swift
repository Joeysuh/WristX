import Foundation
import SwiftUI

enum AppBrand {
    static let appName = "WristX"
    static let platformName = "X"
    static let storagePrefix = "wristx.v5"
    static let callbackScheme = "wristx"
    static let primaryWebURLString = "https://x.com/home"
    static let loginWebURLString = "https://x.com/i/flow/login"
    static let composeBlankURLString = "https://x.com/compose/post"
    static let accentColor = Color(red: 0.11, green: 0.61, blue: 0.94)
    static let inputPlaceholder = "@handle, #topic, or URL"
    static let inputHint = "e.g. @handle, #topic, or https://x.com/..."
    static let apiTokenTitle = "X API v2 Token (Optional)"
    static let apiTokenPlaceholder = "Paste X OAuth 2.0 Bearer token"
    static let apiSetupHint = "Sign in directly to your real X account in the Feed tab ($0). Optional RSS / Atom / JSON Feed URL or X API v2 token enables native card mode."

    static var defaultAccounts: [AccountProfile] {
        [
            AccountProfile(label: "X Account", handle: "", colorHex: "1d9bf0", ephemeralWebSession: false)
        ]
    }

    static let defaultChannels: [FeedChannel] = [
        FeedChannel(title: "Home", query: "home", webURLString: "https://x.com/home", symbolName: "house.fill"),
        FeedChannel(title: "Explore", query: "explore", webURLString: "https://x.com/explore", symbolName: "safari.fill"),
        FeedChannel(title: "Alerts", query: "notifications", webURLString: "https://x.com/notifications", symbolName: "bell.fill"),
        FeedChannel(title: "DMs", query: "messages", webURLString: "https://x.com/messages", symbolName: "envelope.fill"),
        FeedChannel(title: "Saved", query: "bookmarks", webURLString: "https://x.com/i/bookmarks", symbolName: "bookmark.fill")
    ]

    static func searchWebURL(query: String) -> URL? {
        let trimmed = query.trimmed
        guard !trimmed.isEmpty else { return URL(string: "https://x.com/explore") }
        var comps = URLComponents(string: "https://x.com/search")
        comps?.queryItems = [URLQueryItem(name: "q", value: trimmed), URLQueryItem(name: "f", value: "live")]
        return comps?.url
    }

    static func parseChannelInput(_ raw: String) -> FeedChannel? {
        let trimmed = raw.trimmed
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            guard let url = URL(string: trimmed), let host = url.host else { return nil }
            let label = url.path.count > 1 ? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) : host
            return FeedChannel(title: label, query: label, webURLString: trimmed, symbolName: "globe")
        }
        if trimmed.hasPrefix("@") {
            let handle = String(trimmed.dropFirst()).filter { $0.isLetter || $0.isNumber || $0 == "_" }
            guard !handle.isEmpty else { return nil }
            return FeedChannel(title: "@\(handle)", query: "@\(handle)", webURLString: "https://x.com/\(handle)", symbolName: "person.fill")
        }
        guard let searchURL = searchWebURL(query: trimmed)?.absoluteString else { return nil }
        return FeedChannel(title: trimmed, query: trimmed, webURLString: searchURL, symbolName: "magnifyingglass")
    }

    static func composeWebURL(text: String, destination: String) -> URL? {
        let trimmed = text.trimmed
        guard !trimmed.isEmpty else { return URL(string: composeBlankURLString) }
        var comps = URLComponents(string: "https://x.com/intent/post")
        comps?.queryItems = [URLQueryItem(name: "text", value: trimmed)]
        return comps?.url
    }
}
