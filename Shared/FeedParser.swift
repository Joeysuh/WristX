import Foundation

/// Zero-dependency universal feed parser turning free RSS 2.0, Atom, JSON Feed v1.1,
/// and native `[SocialPost]` URLs into crisp OLED social cards.
enum UniversalFeedParser {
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
    private static let rfcFormatters: [DateFormatter] = [
        "EEE, dd MMM yyyy HH:mm:ss Z",
        "EEE, d MMM yyyy HH:mm:ss Z",
        "EEE, dd MMM yyyy HH:mm:ss zzz",
        "dd MMM yyyy HH:mm:ss Z"
    ].map { fmt in
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = fmt
        return f
    }

    private static let genericTags: Set<String> = [
        "uncategorized", "general", "rss", "feed", "news", "blog", "posts", "articles", "all", "default"
    ]
    private static let junkImageTokens = [
        "1x1", "pixel", "spacer", "doubleclick", "googlesyndication", "feedburner",
        "gravatar.com/avatar", "wp-includes/images/smilies", "tracking", "beacon",
        "ads.", "/ads/", "blank.gif", "clear.gif", ".svg", ".ico", "emoji"
    ]
    private static let imgTagRegex = try? NSRegularExpression(pattern: #"<img\b[^>]*>"#, options: .caseInsensitive)
    private static let redditLinkAnchorRegex = try? NSRegularExpression(
        pattern: #"<a\b[^>]*href=["'](https?://[^"']+)["'][^>]*>\s*\[link\]\s*</a>"#,
        options: .caseInsensitive
    )

    static func fetch(urlString: String) async throws -> [SocialPost] {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw APIError.invalidURL
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 18
        req.setValue(
            "application/rss+xml, application/atom+xml, application/feed+json, application/json, application/xml, text/xml, */*",
            forHTTPHeaderField: "Accept"
        )
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw APIError.httpStatus(http.statusCode, "Custom feed failed")
        }
        return try parse(data: data, sourceURL: url)
    }

    static func parse(data: Data, sourceURL: URL) throws -> [SocialPost] {
        if let direct = try? JSONDecoder().decode([SocialPost].self, from: data), !direct.isEmpty {
            return direct
        }
        if let jsonFeed = try? JSONDecoder().decode(JSONFeedDocument.self, from: data),
           let items = jsonFeed.items, !items.isEmpty {
            return parseJSONFeed(jsonFeed, items: items, sourceURL: sourceURL)
        }
        let xmlPosts = RSSAtomXMLParser(sourceURL: sourceURL).parse(data: data)
        if !xmlPosts.isEmpty { return xmlPosts }
        throw APIError.decodingFailed
    }

    private static func parseJSONFeed(_ doc: JSONFeedDocument, items: [JSONFeedDocument.Item], sourceURL: URL) -> [SocialPost] {
        let feedTitle = (doc.title?.strippingHTMLTags).flatMap { $0.isEmpty ? nil : $0 } ?? (cleanDomain(from: sourceURL) ?? "Feed")
        return items.prefix(30).compactMap { item in
            let authorRaw = item.authors?.first?.name ?? item.author?.name ?? feedTitle
            let link = (item.url ?? item.external_url ?? sourceURL.absoluteString).trimmed
            let base = URL(string: link) ?? sourceURL
            let htmlImages = extractImages(from: item.content_html ?? "", baseURL: base)
            let directCandidates: [(String, Int)] = [
                (item.banner_image, 900_000),
                (item.image, 800_000)
            ].compactMap { raw, score in resolveImageURL(raw, baseURL: base).map { ($0, score) } }
            let attachImages: [(String, Int)] = (item.attachments ?? []).compactMap { att in
                guard (att.mime_type ?? "").lowercased().hasPrefix("image/") else { return nil }
                return resolveImageURL(att.url, baseURL: base).map { ($0, 750_000) }
            }
            let gallery = rankImages(directCandidates + attachImages + htmlImages)
            let video = item.attachments?.first(where: { ($0.mime_type ?? "").lowercased().hasPrefix("video/") })?.url
            let bodySource = (item.content_text?.trimmed.isEmpty == false)
                ? (item.content_text ?? "")
                : ((item.summary?.trimmed.isEmpty == false) ? (item.summary ?? "") : (item.content_html ?? ""))
            return makePost(
                id: item.id ?? link,
                authorRaw: authorRaw,
                feedTitle: feedTitle,
                rawTitle: item.title,
                rawBody: bodySource,
                dateISO: item.date_published ?? item.date_modified,
                gallery: gallery,
                videoURL: video,
                webURL: link,
                externalURL: item.external_url ?? link,
                tags: item.tags ?? []
            )
        }
    }

    fileprivate static func makePost(
        id: String,
        authorRaw: String,
        feedTitle: String,
        rawTitle: String?,
        rawBody: String,
        dateISO: String?,
        gallery: [String],
        videoURL: String?,
        webURL: String,
        externalURL: String,
        tags: [String]
    ) -> SocialPost? {
        let title = rawTitle.map { cleanText($0, maxLength: 180) }.flatMap { $0.isEmpty ? nil : $0 }
        var body = cleanText(rawBody, maxLength: 520)
        if let title {
            let normTitle = title.lowercased()
            if body.lowercased() == normTitle {
                body = ""
            } else if body.lowercased().hasPrefix(normTitle) {
                body = body.dropFirst(title.count).trimmingCharacters(in: CharacterSet(charactersIn: " \t\n:-–—|•"))
            }
        }
        guard title != nil || !body.isEmpty || !gallery.isEmpty || videoURL != nil else { return nil }

        let author = cleanAuthor(authorRaw, fallback: feedTitle)
        let extURL = externalURL.trimmed.isEmpty ? webURL : externalURL.trimmed
        let isReddit = AppBrand.platformName == "Reddit"
        return SocialPost(
            id: id.trimmed.isEmpty ? webURL : id.trimmed,
            author: author,
            handle: isReddit ? "r/\(feedTitle.replacingOccurrences(of: "r/", with: ""))" : feedTitle,
            avatarInitials: initials(from: author),
            avatarColorHex: isReddit ? "ff4500" : "1d9bf0",
            community: isReddit ? feedTitle : nil,
            relativeTime: relativeTime(iso: dateISO),
            title: title,
            body: body,
            imageURLString: gallery.first,
            mediaGalleryURLStrings: gallery,
            videoURLString: videoURL,
            externalLinkURLString: extURL,
            externalLinkDomain: cleanDomain(from: URL(string: extURL)),
            flairText: pickFlair(from: tags),
            webURLString: webURL
        )
    }

    static func initials(from name: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: #"^(?:u/|r/|@)"#, with: "", options: .regularExpression)
            .trimmed
        let parts = cleaned.split(separator: " ")
        if parts.count >= 2, let a = parts[0].first, let b = parts[1].first {
            return "\(a)\(b)".uppercased()
        }
        let prefix = String(cleaned.prefix(2)).uppercased()
        return prefix.isEmpty ? "FD" : prefix
    }

    static func cleanDomain(from url: URL?) -> String? {
        guard let host = url?.host?.lowercased(), !host.isEmpty else { return nil }
        for prefix in ["www.", "m.", "amp."] where host.hasPrefix(prefix) {
            return String(host.dropFirst(prefix.count))
        }
        return host
    }

    static func formatDuration(seconds: Int) -> String {
        let total = max(1, seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func relativeTime(iso: String?) -> String {
        guard let raw = iso?.trimmed, !raw.isEmpty else { return "now" }
        let date = isoWithFrac.date(from: raw)
            ?? isoBasic.date(from: raw)
            ?? rfcFormatters.lazy.compactMap { $0.date(from: raw) }.first
        return relativeTime(date: date)
    }

    static func relativeTime(utc: Double?) -> String {
        relativeTime(date: utc.map(Date.init(timeIntervalSince1970:)))
    }

    static func relativeTime(date: Date?) -> String {
        guard let date else { return "now" }
        let diff = max(0, Int(Date().timeIntervalSince(date)))
        if diff < 60 { return "\(diff)s" }
        if diff < 3600 { return "\(diff / 60)m" }
        if diff < 86400 { return "\(diff / 3600)h" }
        return "\(diff / 86400)d"
    }

    fileprivate static func cleanText(_ raw: String, maxLength: Int) -> String {
        guard !raw.isEmpty else { return "" }
        var s = raw
            .replacingOccurrences(of: "<![CDATA[", with: "")
            .replacingOccurrences(of: "]]>", with: "")
            .replacingOccurrences(of: #"<(script|style|noscript)[^>]*>[\s\S]*?</\1>"#, with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<!--[\s\S]*?-->"#, with: " ", options: .regularExpression)
        // First unescape exposes double-escaped HTML found in WordPress/Reddit RSS.
        if s.contains("&lt;") { s = s.unescapingHTMLEntities }
        s = s
            .replacingOccurrences(of: #"</?(?:p|div|br|li|tr|h[1-6]|blockquote)[^>]*>"#, with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
            .unescapingHTMLEntities
            .replacingOccurrences(of: #"submitted by\s+/u/\S+.*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\[(?:link|comments)\]"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"The post\s+.+\s+appeared first on\s+.*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"(?:Read more|Read the full (?:article|story|post)|Continue reading)(?:[:\s….\-→].*)?$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\[\s*(?:\.\.\.|…)\s*\]$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "|•")))
        guard s.count > maxLength else { return s }
        let slice = String(s.prefix(maxLength))
        if let lastSpace = slice.lastIndex(of: " "), slice.distance(from: slice.startIndex, to: lastSpace) > maxLength / 2 {
            return String(slice[..<lastSpace]).trimmed + "…"
        }
        return slice.trimmed + "…"
    }

    private static func cleanAuthor(_ raw: String, fallback: String) -> String {
        var s = raw.strippingHTMLTags
        if let match = s.range(of: #"\(([^)]+)\)"#, options: .regularExpression), s.contains("@") {
            s = String(s[match]).trimmingCharacters(in: CharacterSet(charactersIn: "() ")).trimmed
        } else if s.lowercased().hasPrefix("/u/") {
            s = String(s.dropFirst())
        } else if s.contains("@") && s.contains(".") && !s.contains(" ") {
            s = ""
        }
        return s.isEmpty ? fallback : s
    }

    fileprivate static func pickFlair(from tags: [String]) -> String? {
        for raw in tags {
            let cleaned = raw.strippingHTMLTags
                .components(separatedBy: "/").last?
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "#"))) ?? ""
            guard cleaned.count >= 2, cleaned.count <= 22,
                  !genericTags.contains(cleaned.lowercased()) else { continue }
            return cleaned == cleaned.lowercased() ? cleaned.capitalized : cleaned
        }
        return nil
    }

    fileprivate static func resolveImageURL(_ raw: String?, baseURL: URL) -> String? {
        guard let candidate = raw?.unescapingHTMLEntities.trimmed,
              !candidate.isEmpty,
              !candidate.lowercased().hasPrefix("data:"),
              let resolved = URL(string: candidate, relativeTo: baseURL)?.absoluteURL,
              let scheme = resolved.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return nil
        }
        let lower = resolved.absoluteString.lowercased()
        if junkImageTokens.contains(where: { lower.contains($0) }) { return nil }
        return resolved.absoluteString
    }

    fileprivate static func imageScore(url: String, width: Int? = nil, height: Int? = nil, baseBonus: Int = 0) -> Int? {
        if let w = width, w > 0, w <= 16 { return nil }
        if let h = height, h > 0, h <= 16 { return nil }
        var score = baseBonus + ((width ?? 0) * (height ?? (width ?? 0)))
        let lower = url.lowercased()
        if lower.contains("large") || lower.contains("orig") || lower.contains("1200") || lower.contains("1080") { score += 50_000 }
        if lower.contains("thumb") || lower.contains("small") || lower.contains("avatar") || lower.contains("icon") || lower.contains("150x150") { score -= 120_000 }
        return score
    }

    fileprivate static func extractImages(from html: String, baseURL: URL) -> [(String, Int)] {
        guard !html.isEmpty, let regex = imgTagRegex else { return [] }
        let source = html.contains("&lt;") ? html.unescapingHTMLEntities : html
        let ns = source as NSString
        var out: [(String, Int)] = []
        for match in regex.matches(in: source, range: NSRange(location: 0, length: ns.length)).prefix(8) {
            let tag = ns.substring(with: match.range)
            let w = attribute("width", in: tag).flatMap(Int.init)
            let h = attribute("height", in: tag).flatMap(Int.init)
            let rawURL = bestSrcsetURL(from: attribute("srcset", in: tag))
                ?? attribute("data-src", in: tag)
                ?? attribute("data-lazy-src", in: tag)
                ?? attribute("src", in: tag)
            guard let resolved = resolveImageURL(rawURL, baseURL: baseURL),
                  let score = imageScore(url: resolved, width: w, height: h, baseBonus: 200_000) else { continue }
            out.append((resolved, score))
        }
        return out
    }

    fileprivate static func extractRedditExternalURL(from html: String) -> String? {
        guard !html.isEmpty, let regex = redditLinkAnchorRegex else { return nil }
        let source = html.contains("&lt;") ? html.unescapingHTMLEntities : html
        let ns = source as NSString
        guard let match = regex.firstMatch(in: source, range: NSRange(location: 0, length: ns.length)),
              match.range(at: 1).location != NSNotFound else { return nil }
        let url = ns.substring(with: match.range(at: 1)).unescapingHTMLEntities
        let host = cleanDomain(from: URL(string: url)) ?? ""
        return (host == "reddit.com" || host.hasSuffix(".reddit.com") || host == "redd.it") ? nil : url
    }

    fileprivate static func rankImages(_ candidates: [(String, Int)]) -> [String] {
        var bestByURL: [String: Int] = [:]
        for (url, score) in candidates {
            bestByURL[url] = max(bestByURL[url] ?? Int.min, score)
        }
        return bestByURL.sorted { $0.value > $1.value }.prefix(4).map(\.key)
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = #"\b"# + NSRegularExpression.escapedPattern(for: name) + #"\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let ns = tag as NSString
        guard let m = regex.firstMatch(in: tag, range: NSRange(location: 0, length: ns.length)) else { return nil }
        for g in 1...3 where m.range(at: g).location != NSNotFound {
            return ns.substring(with: m.range(at: g))
        }
        return nil
    }

    private static let srcsetRegex = try? NSRegularExpression(pattern: #"(\S+)\s+(\d+)w"#)

    private static func bestSrcsetURL(from srcset: String?) -> String? {
        guard let srcset, !srcset.isEmpty, let regex = srcsetRegex else { return nil }
        let ns = srcset as NSString
        return regex.matches(in: srcset, range: NSRange(location: 0, length: ns.length))
            .compactMap { m -> (String, Int)? in
                guard m.range(at: 1).location != NSNotFound,
                      let w = Int(ns.substring(with: m.range(at: 2))) else { return nil }
                return (ns.substring(with: m.range(at: 1)), w)
            }
            .max(by: { $0.1 < $1.1 })?.0
    }
}

private struct JSONFeedDocument: Decodable {
    struct Author: Decodable { let name: String? }
    struct Attachment: Decodable { let url, mime_type: String? }
    struct Item: Decodable {
        let id, url, external_url, title, content_text, content_html, summary: String?
        let image, banner_image, date_published, date_modified: String?
        let author: Author?
        let authors: [Author]?
        let attachments: [Attachment]?
        let tags: [String]?
    }
    let title: String?
    let items: [Item]?
}

private final class RSSAtomXMLParser: NSObject, XMLParserDelegate {
    private let sourceURL: URL
    private var posts: [SocialPost] = []
    private var stack: [String] = []
    private var feedTitle = ""
    private var insideItem = false

    private var curId = "", curTitle = "", curSummary = "", curContent = ""
    private var curAuthor = "", curLink = "", curDate = ""
    private var curTags: [String] = []
    private var curImages: [(String, Int)] = []
    private var curVideo: String?

    init(sourceURL: URL) { self.sourceURL = sourceURL }

    func parse(data: Data) -> [SocialPost] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return Array(posts.prefix(30))
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attrs: [String: String]) {
        let name = elementName.lowercased()
        stack.append(name)

        if name == "item" || name == "entry" {
            insideItem = true
            curId = ""; curTitle = ""; curSummary = ""; curContent = ""
            curAuthor = ""; curLink = ""; curDate = ""
            curTags = []; curImages = []; curVideo = nil
            return
        }
        guard insideItem else { return }

        switch name {
        case "link":
            if let href = attrs["href"], !href.isEmpty {
                let rel = (attrs["rel"] ?? "alternate").lowercased()
                if rel == "alternate" || curLink.isEmpty { curLink = href }
                else if rel == "enclosure", let type = attrs["type"]?.lowercased(), type.hasPrefix("image/") {
                    appendImage(href, attrs: attrs, bonus: 650_000)
                }
            }
        case "category":
            if let tag = attrs["label"] ?? attrs["term"], !tag.isEmpty { curTags.append(tag) }
        case "enclosure", "media:content", "media:thumbnail", "itunes:image":
            guard let url = attrs["url"] ?? attrs["href"], !url.isEmpty else { return }
            let type = (attrs["type"] ?? "").lowercased()
            let lower = url.lowercased()
            if type.hasPrefix("video/") || lower.hasSuffix(".mp4") || lower.hasSuffix(".m4v") || lower.hasSuffix(".mov") {
                if curVideo == nil { curVideo = url }
            } else if (type.isEmpty || type.hasPrefix("image/"))
                        && !lower.hasSuffix(".mp3") && !lower.hasSuffix(".m4a") && !lower.hasSuffix(".wav") && !lower.hasSuffix(".ogg") && !lower.hasSuffix(".pdf") {
                let bonus = name == "media:content" ? 700_000 : (name == "enclosure" ? 650_000 : 500_000)
                appendImage(url, attrs: attrs, bonus: bonus)
            }
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        appendText(string)
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let str = String(data: CDATABlock, encoding: .utf8) { appendText(str) }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = elementName.lowercased()
        defer { if !stack.isEmpty { stack.removeLast() } }
        guard name == "item" || name == "entry" else { return }
        insideItem = false

        let link = curLink.trimmed.isEmpty ? sourceURL.absoluteString : curLink.trimmed
        let base = URL(string: link) ?? sourceURL
        let rawHTML = curContent + " " + curSummary
        let gallery = UniversalFeedParser.rankImages(curImages + UniversalFeedParser.extractImages(from: rawHTML, baseURL: base))
        let bodySource = curSummary.trimmed.count >= 40 ? curSummary : (curContent.trimmed.isEmpty ? curSummary : curContent)
        let extLink = link.contains("/comments/") ? (UniversalFeedParser.extractRedditExternalURL(from: rawHTML) ?? link) : link

        if let post = UniversalFeedParser.makePost(
            id: curId,
            authorRaw: curAuthor,
            feedTitle: feedTitle.strippingHTMLTags.isEmpty ? (UniversalFeedParser.cleanDomain(from: sourceURL) ?? "Feed") : feedTitle.strippingHTMLTags,
            rawTitle: curTitle,
            rawBody: bodySource,
            dateISO: curDate,
            gallery: gallery,
            videoURL: curVideo,
            webURL: link,
            externalURL: extLink,
            tags: curTags
        ) {
            posts.append(post)
        }
    }

    private func appendText(_ string: String) {
        guard let current = stack.last else { return }
        let parent = stack.dropLast().last ?? ""
        if !insideItem {
            if current == "title" && (parent == "channel" || parent == "feed") { feedTitle += string }
            return
        }
        switch current {
        case "title" where parent == "item" || parent == "entry": curTitle += string
        case "description", "summary": curSummary += string
        case "content", "content:encoded": curContent += string
        case "guid", "id": curId += string
        case "link" where parent == "item" || parent == "entry": curLink += string
        case "author", "dc:creator", "name": curAuthor += string
        case "pubdate", "published", "updated", "dc:date": curDate += string
        case "category": curTags.append(string)
        default: break
        }
    }

    private func appendImage(_ raw: String, attrs: [String: String], bonus: Int) {
        guard let resolved = UniversalFeedParser.resolveImageURL(raw, baseURL: sourceURL),
              let score = UniversalFeedParser.imageScore(
                  url: resolved,
                  width: attrs["width"].flatMap(Int.init),
                  height: attrs["height"].flatMap(Int.init),
                  baseBonus: bonus
              ) else { return }
        curImages.append((resolved, score))
    }
}
