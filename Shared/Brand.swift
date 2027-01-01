import Foundation
import SwiftUI

enum AppBrand {
    static let appName = "WristX"
    static let platformName = "X"
    static let storagePrefix = "wristx.v2"
    static let callbackScheme = "wristx"
    static let primaryWebURLString = "https://x.com/home"
    static let loginWebURLString = "https://x.com/i/flow/login"
    static let composeBlankURLString = "https://x.com/compose/post"
    static let accentColor = Color(red: 0.11, green: 0.61, blue: 0.94)
    static let inputPlaceholder = "@handle or topic"
    static let inputHint = "e.g. @SpaceX, @NASA, or search term"
    static let apiTokenTitle = "X API v2 Token (Optional)"
    static let apiTokenPlaceholder = "Paste X OAuth2 / Bearer token"
    static let apiSetupHint = "100% free via Live Web mode or any free RSS, Atom, or JSON Feed URL. Optional official X API v2 token enables direct native reads and writes for this account."

    static var defaultAccounts: [AccountProfile] {
        [
            AccountProfile(label: "Main", handle: "@main", colorHex: "1d9bf0", ephemeralWebSession: false),
            AccountProfile(label: "Alt", handle: "@alt", colorHex: "a855f7", ephemeralWebSession: true),
            AccountProfile(label: "Guest", handle: "Private", colorHex: "64748b", ephemeralWebSession: true)
        ]
    }

    static func searchWebURL(query: String) -> URL? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return URL(string: "https://x.com/explore") }
        var comps = URLComponents(string: "https://x.com/search")
        comps?.queryItems = [URLQueryItem(name: "q", value: trimmed), URLQueryItem(name: "src", value: "typed_query")]
        return comps?.url
    }

    static let defaultChannels: [FeedChannel] = [
        FeedChannel(title: "For You", query: "home", webURLString: "https://x.com/home", symbolName: "sparkles"),
        FeedChannel(title: "Following", query: "following", webURLString: "https://x.com/home", symbolName: "person.2.fill"),
        FeedChannel(title: "@SpaceX", query: "@SpaceX", webURLString: "https://x.com/SpaceX", symbolName: "flame.fill"),
        FeedChannel(title: "@NASA", query: "@NASA", webURLString: "https://x.com/NASA", symbolName: "globe.americas.fill"),
        FeedChannel(title: "Explore", query: "explore", webURLString: "https://x.com/explore", symbolName: "magnifyingglass")
    ]

    static func parseChannelInput(_ raw: String) -> FeedChannel? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("@") {
            let clean = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return nil }
            let encoded = clean.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? clean
            return FeedChannel(
                title: "@\(clean)",
                query: "@\(clean)",
                webURLString: "https://x.com/\(encoded)",
                symbolName: "at"
            )
        }

        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            guard let url = URL(string: trimmed), let host = url.host else { return nil }
            let label = url.path.count > 1 ? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) : host
            return FeedChannel(title: label, query: label, webURLString: trimmed, symbolName: "globe")
        }

        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
        return FeedChannel(
            title: trimmed,
            query: trimmed,
            webURLString: "https://x.com/search?q=\(encoded)",
            symbolName: "magnifyingglass"
        )
    }

    static func composeWebURL(text: String, destination: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return URL(string: composeBlankURLString) }
        var comps = URLComponents(string: "https://x.com/intent/post")
        comps?.queryItems = [URLQueryItem(name: "text", value: trimmed)]
        return comps?.url
    }

    static let previewPosts: [SocialPost] = [
        SocialPost(
            id: "wx-preview-1",
            author: "SpaceX",
            handle: "@SpaceX",
            isVerified: true,
            avatarInitials: "SX",
            avatarColorHex: "111827",
            community: nil,
            relativeTime: "2m",
            title: nil,
            body: "Liftoff of Falcon 9 carrying Crew-12 from Launch Complex 39A in Florida!",
            imageURLString: "https://images-assets.nasa.gov/video/KSC-20260213-MH-CSH01-0001-CCP_SpaceX_Crew_12_Launch_Clips-M19013/KSC-20260213-MH-CSH01-0001-CCP_SpaceX_Crew_12_Launch_Clips-M19013~thumb.jpg",
            videoURLString: "https://images-assets.nasa.gov/video/KSC-20260213-MH-CSH01-0001-CCP_SpaceX_Crew_12_Launch_Clips-M19013/KSC-20260213-MH-CSH01-0001-CCP_SpaceX_Crew_12_Launch_Clips-M19013~mobile.mp4",
            videoDurationLabel: "2:23",
            flairText: "Launch",
            webURLString: "https://x.com/SpaceX",
            likeCount: 48210,
            commentCount: 1412,
            repostCount: 6210,
            isLiked: false,
            isDownvoted: false,
            isReposted: false,
            isBookmarked: false,
            isRepostItem: false,
            comments: [
                SocialComment(id: "wx-c1-1", author: "Marcus Chen", handle: "@marcus_orbit", text: "That night ignition plume lit up the entire coast!", relativeTime: "1m", score: 312, depth: 0),
                SocialComment(id: "wx-c1-2", author: "Elena Vance", handle: "@astroelena", text: "Clean MECO and stage separation as always.", relativeTime: "1m", score: 128, depth: 1)
            ]
        ),
        SocialPost(
            id: "wx-preview-2",
            author: "NASA",
            handle: "@NASA",
            isVerified: true,
            avatarInitials: "NA",
            avatarColorHex: "1d4ed8",
            community: nil,
            relativeTime: "14m",
            title: nil,
            body: "Two deep-space classics side by side: the glowing filaments of the Crab Nebula 6,500 light-years away and the expanding shell of the Bubble Nebula captured by Hubble. Swipe to compare both frames.",
            imageURLString: "https://upload.wikimedia.org/wikipedia/commons/thumb/0/00/Crab_Nebula.jpg/960px-Crab_Nebula.jpg",
            mediaGalleryURLStrings: [
                "https://upload.wikimedia.org/wikipedia/commons/thumb/0/00/Crab_Nebula.jpg/960px-Crab_Nebula.jpg",
                "https://images-assets.nasa.gov/image/GSFC_20171208_Archive_e000382/GSFC_20171208_Archive_e000382~small.jpg"
            ],
            videoURLString: nil,
            videoDurationLabel: nil,
            flairText: "Gallery",
            webURLString: "https://x.com/NASA",
            likeCount: 72400,
            commentCount: 890,
            repostCount: 9410,
            isLiked: false,
            isDownvoted: false,
            isReposted: false,
            isBookmarked: false,
            isRepostItem: false,
            comments: [
                SocialComment(id: "wx-c2-1", author: "DeepSky Lab", handle: "@deepskylab", text: "Swipe to the second image and turn the Digital Crown to zoom into the Bubble Nebula shockfront.", relativeTime: "9m", score: 420, depth: 0)
            ]
        ),
        SocialPost(
            id: "wx-preview-3",
            author: "NASA Sun",
            handle: "@NASASun",
            isVerified: true,
            avatarInitials: "NS",
            avatarColorHex: "ea580c",
            community: nil,
            relativeTime: "31m",
            title: nil,
            body: "M-class solar flare erupting off the Sun's limb captured by the Solar Dynamics Observatory.",
            imageURLString: "https://images-assets.nasa.gov/video/GSFC_20160426_SDO_m12224_SolarFlare/GSFC_20160426_SDO_m12224_SolarFlare~thumb.jpg",
            videoURLString: "https://images-assets.nasa.gov/video/GSFC_20160426_SDO_m12224_SolarFlare/GSFC_20160426_SDO_m12224_SolarFlare~mobile.mp4",
            videoDurationLabel: "1:19",
            flairText: "Solar",
            webURLString: "https://x.com/NASASun",
            likeCount: 19300,
            commentCount: 412,
            repostCount: 3120,
            isLiked: false,
            isDownvoted: false,
            isReposted: false,
            isBookmarked: false,
            isRepostItem: false,
            comments: [
                SocialComment(id: "wx-c3-1", author: "Aurora Watch", handle: "@aurorawatchca", text: "Northern lights forecast looking strong across Canada this week!", relativeTime: "18m", score: 205, depth: 0)
            ]
        ),
        SocialPost(
            id: "wx-preview-4",
            author: "Orbit Notes",
            handle: "@OrbitNotes",
            isVerified: false,
            avatarInitials: "ON",
            avatarColorHex: "7c3aed",
            community: nil,
            relativeTime: "48m",
            title: "Season Finale Breakdown: The Relay Signal Twist",
            body: "Major finale spoiler ahead. The distress beacon repeating from Europa was not sent by the first survey crew — it was bounced back from the station's own drift telemetry seven years earlier, explaining why every timestamp shifted by exactly 41 minutes.",
            imageURLString: nil,
            videoURLString: nil,
            videoDurationLabel: nil,
            flairText: "Spoiler",
            isSpoiler: true,
            webURLString: "https://x.com/explore",
            likeCount: 8640,
            commentCount: 624,
            repostCount: 1180,
            isLiked: false,
            isDownvoted: false,
            isReposted: false,
            isBookmarked: false,
            isRepostItem: false,
            comments: [
                SocialComment(id: "wx-c4-1", author: "Maya Lin", handle: "@mayalin_sf", text: "That explains why the flight recorder checksum matched episode one word for word. Brilliant foreshadowing.", relativeTime: "41m", score: 518, depth: 0),
                SocialComment(id: "wx-c4-2", author: "Orbit Notes", handle: "@OrbitNotes", text: "Exactly! If you rewatch the airlock scene in episode three, the 41-minute offset is already visible on the navigation display.", relativeTime: "36m", score: 342, depth: 1),
                SocialComment(id: "wx-c4-3", author: "Devon Park", handle: "@devonpark", text: "Just scrubbed back to verify and it is right there in the top corner. Wild attention to detail.", relativeTime: "24m", score: 164, depth: 2),
                SocialComment(id: "wx-c4-4", author: "Claire Moreau", handle: "@clairem", text: "The soundtrack cue fading out right before the reveal was perfection.", relativeTime: "15m", score: 97, depth: 0)
            ]
        ),
        SocialPost(
            id: "wx-preview-5",
            author: "NASA Webb",
            handle: "@NASAWebb",
            isVerified: true,
            avatarInitials: "NW",
            avatarColorHex: "0284c7",
            community: nil,
            relativeTime: "1h",
            title: "How Webb's Infrared Mirrors Peer Through Galactic Dust",
            body: "Full mission overview covering Webb's gold-coated beryllium mirror segments, cryogenic sunshield, and latest deep-field spectroscopy targets.",
            imageURLString: "https://images-assets.nasa.gov/image/PIA15416/PIA15416~small.jpg",
            videoURLString: nil,
            videoDurationLabel: nil,
            externalLinkURLString: "https://science.nasa.gov/mission/webb/",
            externalLinkDomain: "science.nasa.gov",
            flairText: "Deep Dive",
            webURLString: "https://x.com/NASAWebb",
            likeCount: 14920,
            commentCount: 308,
            repostCount: 2740,
            isLiked: false,
            isDownvoted: false,
            isReposted: false,
            isBookmarked: false,
            isRepostItem: false,
            comments: [
                SocialComment(id: "wx-c5-1", author: "Optics Daily", handle: "@opticsdaily", text: "The five-layer tennis-court sunshield keeping instruments below 40 Kelvin is still my favorite piece of aerospace engineering.", relativeTime: "42m", score: 189, depth: 0)
            ]
        )
    ]
}
