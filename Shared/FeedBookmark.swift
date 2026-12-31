import Foundation

struct FeedBookmark: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var title: String
    var urlString: String
    var symbolName: String

    init(
        id: UUID = UUID(),
        title: String,
        urlString: String,
        symbolName: String = "globe"
    ) {
        self.id = id
        self.title = title
        self.urlString = urlString
        self.symbolName = symbolName
    }

    var url: URL? {
        URL(string: urlString)
    }

    static func fromRawURL(_ trimmed: String) -> FeedBookmark? {
        let normalized: String
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            normalized = trimmed
        } else {
            normalized = "https://\(trimmed)"
        }

        guard let parsed = URL(string: normalized), let host = parsed.host, !host.isEmpty else {
            return nil
        }

        let cleanHost = host.replacingOccurrences(of: "www.", with: "")
        let displayTitle = (parsed.path.isEmpty || parsed.path == "/") ? cleanHost : "\(cleanHost)\(parsed.path)"
        return FeedBookmark(title: displayTitle, urlString: normalized, symbolName: "globe")
    }
}
