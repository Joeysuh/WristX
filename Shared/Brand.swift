import Foundation
import SwiftUI

enum AppBrand {
    static let appName = "WristX"
    static let primaryActionTitle = "Open X"
    static let primarySymbol = "bolt.horizontal.circle.fill"
    static let primaryURLString = "https://x.com/home"
    static let callbackScheme = "wristx"
    static let storagePrefix = "wristx"
    static let inputPlaceholder = "@handle or x.com/..."
    static let inputHint = "e.g. @nasa, x.com/explore"
    static let defaultStaySignedIn = true
    static let signedInSubtitle = "Like, reply & repost"
    static let guestSubtitle = "Browse only · no login"
    static let composeTitle = "Quick Post"
    static let composePlaceholder = "Dictate or type your post..."
    static let composeDestinationPlaceholder: String? = nil
    static let composeBlankURLString = "https://x.com/compose/post"
    static let interactionHint = "Keeps your X login saved so Like, Reply, Repost, Bookmark & Post work. Tap any reply box to dictate, scribble, or type from iPhone."
    static let accentColor = Color.blue

    static let defaultBookmarks: [FeedBookmark] = [
        FeedBookmark(title: "Home Feed", urlString: "https://x.com/home", symbolName: "house.fill"),
        FeedBookmark(title: "Explore", urlString: "https://x.com/explore", symbolName: "magnifyingglass"),
        FeedBookmark(title: "Notifications", urlString: "https://x.com/notifications", symbolName: "bell.fill"),
        FeedBookmark(title: "Messages", urlString: "https://x.com/messages", symbolName: "envelope.fill"),
        FeedBookmark(title: "Bookmarks", urlString: "https://x.com/i/bookmarks", symbolName: "bookmark.fill"),
        FeedBookmark(title: "New Post", urlString: "https://x.com/compose/post", symbolName: "square.and.pencil")
    ]

    static func composeURL(text: String, destination: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return URL(string: composeBlankURLString)
        }
        var components = URLComponents(string: "https://x.com/intent/post")
        components?.queryItems = [URLQueryItem(name: "text", value: trimmed)]
        return components?.url
    }

    static func parseQuickInput(_ raw: String) -> FeedBookmark? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("@") {
            let handle = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !handle.isEmpty else { return nil }
            let encoded = handle.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? handle
            return FeedBookmark(title: "@\(handle)", urlString: "https://x.com/\(encoded)", symbolName: "at")
        }

        if !trimmed.contains(".") && !trimmed.contains("/") && !trimmed.contains(" ") {
            let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trimmed
            return FeedBookmark(title: "@\(trimmed)", urlString: "https://x.com/\(encoded)", symbolName: "at")
        }

        return FeedBookmark.fromRawURL(trimmed)
    }
}
