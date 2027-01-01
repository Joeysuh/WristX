import Foundation

/// Universal zero-dependency feed parser that turns ANY free Custom Feed URL into native zero-URL-bar SocialPost cards.
/// Automatically detects:
/// 1. Native `[SocialPost]` JSON arrays
/// 2. JSON Feed v1.1 (`https://jsonfeed.org/version/1.1`)
/// 3. Standard RSS 2.0 & Atom XML feeds
enum UniversalFeedParser {
    static func parse(data: Data, sourceURL: URL) throws -> [SocialPost] {
        // 1. Native [SocialPost] array
        if let direct = try? JSONDecoder().decode([SocialPost].self, from: data), !direct.isEmpty {
            return direct
        }

        // 2. JSON Feed v1.1
        if let jsonFeed = try? JSONDecoder().decode(JSONFeedDocument.self, from: data),
           let items = jsonFeed.items, !items.isEmpty {
            let feedTitle = (jsonFeed.title ?? sourceURL.host ?? "Feed").unescapingHTMLEntities
            return items.prefix(30).map { item in
                let authorName = (item.authors?.first?.name ?? item.author?.name ?? feedTitle).unescapingHTMLEntities
                let cleanBody = (item.content_text ?? item.summary ?? item.content_html?.strippingHTMLTags ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let img = item.image ?? item.banner_image ?? item.attachments?.first(where: { ($0.mime_type ?? "").hasPrefix("image/") })?.url
                let vid = item.attachments?.first(where: { ($0.mime_type ?? "").hasPrefix("video/") })?.url
                let itemURL = item.url ?? item.external_url ?? sourceURL.absoluteString
                let host = URL(string: itemURL)?.host?.replacingOccurrences(of: "www.", with: "")

                return SocialPost(
                    id: item.id ?? itemURL,
                    author: authorName,
                    handle: feedTitle,
                    isVerified: false,
                    avatarInitials: Self.initials(from: authorName),
                    avatarColorHex: AppBrand.platformName == "X" ? "1d9bf0" : "ff4500",
                    community: AppBrand.platformName == "Reddit" ? feedTitle : nil,
                    relativeTime: Self.relativeTime(iso: item.date_published),
                    title: item.title?.unescapingHTMLEntities,
                    body: cleanBody.isEmpty ? (item.title?.unescapingHTMLEntities ?? "") : cleanBody,
                    imageURLString: img,
                    mediaGalleryURLStrings: img.map { [$0] } ?? [],
                    videoURLString: vid,
                    externalLinkURLString: itemURL,
                    externalLinkDomain: host,
                    webURLString: itemURL
                )
            }
        }

        // 3. RSS 2.0 / Atom XML
        let xmlParser = RSSAtomXMLParser(sourceURL: sourceURL)
        let parsed = xmlParser.parse(data: data)
        if !parsed.isEmpty {
            return parsed
        }

        throw APIError.decodingFailed
    }

    static func initials(from name: String) -> String {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = cleaned.split(separator: " ")
        if parts.count >= 2, let a = parts[0].first, let b = parts[1].first {
            return "\(a)\(b)".uppercased()
        }
        let prefix = String(cleaned.prefix(2)).uppercased()
        return prefix.isEmpty ? "FD" : prefix
    }

    private static let isoWithFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoBasic: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let rfc822: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return f
    }()

    static func relativeTime(iso: String?) -> String {
        guard let raw = iso?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return "now" }
        let date = isoWithFrac.date(from: raw) ?? isoBasic.date(from: raw) ?? rfc822.date(from: raw)
        guard let date else { return "now" }
        let diff = max(0, Int(Date().timeIntervalSince(date)))
        if diff < 60 { return "\(diff)s" }
        if diff < 3600 { return "\(diff / 60)m" }
        if diff < 86400 { return "\(diff / 3600)h" }
        return "\(diff / 86400)d"
    }
}

private struct JSONFeedDocument: Decodable {
    struct Author: Decodable { let name: String? }
    struct Attachment: Decodable { let url: String?; let mime_type: String? }
    struct Item: Decodable {
        let id: String?
        let url: String?
        let external_url: String?
        let title: String?
        let content_text: String?
        let content_html: String?
        let summary: String?
        let image: String?
        let banner_image: String?
        let date_published: String?
        let author: Author?
        let authors: [Author]?
        let attachments: [Attachment]?
    }
    let title: String?
    let items: [Item]?
}

private final class RSSAtomXMLParser: NSObject, XMLParserDelegate {
    private let sourceURL: URL
    private var posts: [SocialPost] = []
    private var feedTitle = ""

    private var insideItem = false
    private var currentElement = ""
    private var curId = ""
    private var curTitle = ""
    private var curBody = ""
    private var curAuthor = ""
    private var curLink = ""
    private var curDate = ""
    private var curImage: String?
    private var curVideo: String?

    init(sourceURL: URL) {
        self.sourceURL = sourceURL
    }

    func parse(data: Data) -> [SocialPost] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return Array(posts.prefix(30))
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String]
    ) {
        let name = elementName.lowercased()
        currentElement = name

        if name == "item" || name == "entry" {
            insideItem = true
            curId = ""
            curTitle = ""
            curBody = ""
            curAuthor = ""
            curLink = ""
            curDate = ""
            curImage = nil
            curVideo = nil
            return
        }

        guard insideItem else { return }

        if name == "link", let href = attributeDict["href"], !href.isEmpty {
            let rel = attributeDict["rel"]?.lowercased() ?? "alternate"
            if rel == "alternate" || curLink.isEmpty {
                curLink = href
            }
        } else if name == "enclosure" || name == "media:content" || name == "media:thumbnail" {
            if let url = attributeDict["url"], !url.isEmpty {
                let type = (attributeDict["type"] ?? "").lowercased()
                if type.hasPrefix("video/") || url.lowercased().hasSuffix(".mp4") {
                    if curVideo == nil { curVideo = url }
                } else if curImage == nil {
                    curImage = url
                }
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if !insideItem {
            if currentElement == "title" {
                feedTitle += string
            }
            return
        }

        switch currentElement {
        case "title": curTitle += string
        case "description", "summary", "content", "content:encoded": curBody += string
        case "guid", "id": curId += string
        case "link": curLink += string
        case "author", "dc:creator", "name": curAuthor += string
        case "pubdate", "published", "updated": curDate += string
        default: break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = elementName.lowercased()
        guard name == "item" || name == "entry" else { return }
        insideItem = false

        let rawHTML = curBody
        if curImage == nil {
            curImage = extractFirstImageSrc(from: rawHTML)
        }

        let cleanFeed = feedTitle.strippingHTMLTags
        let fallbackFeed = cleanFeed.isEmpty ? (sourceURL.host ?? "Feed") : cleanFeed
        let cleanTitle = curTitle.strippingHTMLTags
        let cleanBody = rawHTML.strippingHTMLTags
        let cleanAuthor = curAuthor.strippingHTMLTags
        let cleanLink = curLink.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedLink = cleanLink.isEmpty ? sourceURL.absoluteString : cleanLink
        let resolvedId = curId.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = URL(string: resolvedLink)?.host?.replacingOccurrences(of: "www.", with: "")
        let authorDisplay = cleanAuthor.isEmpty ? fallbackFeed : cleanAuthor

        guard !cleanTitle.isEmpty || !cleanBody.isEmpty else { return }

        posts.append(
            SocialPost(
                id: resolvedId.isEmpty ? resolvedLink : resolvedId,
                author: authorDisplay,
                handle: fallbackFeed,
                isVerified: false,
                avatarInitials: UniversalFeedParser.initials(from: authorDisplay),
                avatarColorHex: AppBrand.platformName == "X" ? "1d9bf0" : "ff4500",
                community: AppBrand.platformName == "Reddit" ? fallbackFeed : nil,
                relativeTime: UniversalFeedParser.relativeTime(iso: curDate),
                title: cleanTitle.isEmpty ? nil : cleanTitle,
                body: cleanBody.isEmpty ? cleanTitle : cleanBody,
                imageURLString: curImage,
                mediaGalleryURLStrings: curImage.map { [$0] } ?? [],
                videoURLString: curVideo,
                externalLinkURLString: resolvedLink,
                externalLinkDomain: host,
                webURLString: resolvedLink
            )
        )
    }

    private func extractFirstImageSrc(from html: String) -> String? {
        guard let range = html.range(of: #"<img[^>]+src=["'](https?://[^"']+)["']"#, options: .regularExpression) else {
            return nil
        }
        let match = String(html[range])
        guard let urlRange = match.range(of: #"https?://[^"']+"#, options: .regularExpression) else {
            return nil
        }
        return String(match[urlRange]).unescapingHTMLEntities
    }
}
