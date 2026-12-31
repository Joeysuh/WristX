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
    static let accentColor = Color.blue

    static let defaultBookmarks: [FeedBookmark] = [
        FeedBookmark(title: "Home Feed", urlString: "https://x.com/home", symbolName: "house.fill"),
        FeedBookmark(title: "Explore", urlString: "https://x.com/explore", symbolName: "magnifyingglass"),
        FeedBookmark(title: "Notifications", urlString: "https://x.com/notifications", symbolName: "bell.fill"),
        FeedBookmark(title: "Bookmarks", urlString: "https://x.com/i/bookmarks", symbolName: "bookmark.fill")
    ]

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
